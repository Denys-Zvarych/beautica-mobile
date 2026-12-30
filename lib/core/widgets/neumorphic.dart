import 'dart:async' show unawaited;
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/local_preview_image.dart';
import 'package:beautica_mobile/core/theme/app_spacing.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';

/// A raised ("extruded") soft surface. The building block for cards, the logo
/// pillow, OTP cells and any resting tactile element.
class NeumorphicCard extends StatelessWidget {
  const NeumorphicCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(VelvetSpacing.lg),
    this.radius = VelvetRadii.card,
    this.shadows = VelvetShadows.extrudedCard,
    this.color = BrandColors.base,
    this.clipContent = false,
    this.showBorder = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final List<BoxShadow> shadows;
  final Color color;

  /// When true, wraps the child in a [ClipRRect] so that content (e.g. a
  /// [NeumorphicInset] that contains a [RepaintBoundary]) cannot bleed outside
  /// the card's rounded corners.
  ///
  /// Defaults to false. Set to true only when the child subtree paints near the
  /// card's corner edges — leaving it false avoids an unnecessary GPU saveLayer
  /// round-trip caused by [ClipRRect] on every frame.
  final bool clipContent;

  /// Opt-in 1 dp [BrandColors.faint] stroke around the card, defaulting to
  /// false so every existing call site (which relies solely on the extruded
  /// shadow pair for depth) is unaffected.
  ///
  /// Exists for the rare card whose [color] fill exactly matches the
  /// surrounding background — the shadow alone reads as a blurry smudge
  /// rather than a distinct shape in that case. `BookingSummaryCards`'
  /// success-screen instance is the first such case: it sits on a
  /// `Scaffold(backgroundColor: BrandColors.base)` with the card itself also
  /// `BrandColors.base`. Uses the same hairline tone
  /// `booking_summary_cards.dart`'s `_SectionRule` already divides sections
  /// with, just at full opacity for a crisper edge.
  ///
  /// When true AND the caller left [shadows] at its default [extrudedCard]
  /// value, the default double-offset emboss shadow is swapped for the
  /// subtler [VelvetShadows.borderedCard] (see that constant's doc) — a
  /// bordered card doesn't need (and visually conflicts with) the heavy
  /// diagonal shadow pair, whose untranslated corner sliver otherwise bleeds
  /// out past the border as a stray pale rectangle. Callers that explicitly
  /// pass their own [shadows] alongside `showBorder: true` are unaffected —
  /// their explicit choice always wins.
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final BorderRadius borderRadius = BorderRadius.circular(radius);
    final Widget content = Padding(padding: padding, child: child);
    final bool usesDefaultShadows = identical(
      shadows,
      VelvetShadows.extrudedCard,
    );
    final List<BoxShadow> effectiveShadows = showBorder && usesDefaultShadows
        ? VelvetShadows.borderedCard
        : shadows;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: borderRadius,
        boxShadow: effectiveShadows,
        border: showBorder
            ? Border.all(color: BrandColors.faint, width: 1)
            : null,
      ),
      child: clipContent
          ? ClipRRect(borderRadius: borderRadius, child: content)
          : content,
    );
  }
}

/// Paints the recessed ("inset") soft-UI effect — a concave well used for text
/// fields and selected/active surfaces. Flutter's [BoxShadow] cannot render
/// inner shadows, so we paint two offset inner glows on a clipped canvas.
class _InsetShadowPainter extends CustomPainter {
  const _InsetShadowPainter._({required this.radius});

  final double radius;

  // ---------------------------------------------------------------------
  // Paints — process-wide singletons (mobile-perf MEDIUM #7, 2026-07-22).
  //
  // Previously these were INSTANCE fields. Combined with NeumorphicInset.build
  // constructing `_InsetShadowPainter(radius: radius)` afresh on every build,
  // that meant three Paint allocations per build of every inset in the app —
  // two of them carrying a MaskFilter.blur. The old "hoisted so they are
  // allocated once per painter instance" comment was true but bought nothing,
  // because a new painter instance WAS the per-build allocation.
  //
  // They depend on nothing instance-specific (not even radius), so they are
  // static. Sharing Paint objects across painters is safe: they are never
  // mutated after construction and painting happens on a single thread —
  // the same pattern the framework itself uses.
  // ---------------------------------------------------------------------
  static final Paint _dark = Paint()
    ..color = BrandColors.shadowDarkButton
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

  static final Paint _light = Paint()
    ..color = BrandColors.shadowLightStrong
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

  static final Paint _fill = Paint()..color = BrandColors.base;

  /// Upper bound on [_painterCache], asserted in [forRadius].
  ///
  /// Mirrors the tripwire on `TimelineStatusDot._decorationsByAccent` and
  /// `_DayChip`'s style caches. Unlike those the key set here is not closed by
  /// an enum, so the cap is empirical: an audit of every `NeumorphicInset`
  /// call site (2026-07-22) found ~12 distinct radii — the `VelvetRadii`
  /// tokens (16 field/button, 24 card/logoTile, 999 pill) plus a handful of
  /// local constants (6, 10, 12, 13, 28, 33, 44, 48, 52). Crucially EVERY one
  /// resolves to a compile-time constant at its call site; the two call sites
  /// that look computed (`height / 2` in `interval_editor.dart` and
  /// `working_hours_screen.dart`) both read a `const double height = 32`.
  ///
  /// The cap is set to roughly double the observed count so introducing a new
  /// design token does not trip it, while a genuinely layout-derived radius
  /// (which would make this map an unbounded leak rather than the fixed table
  /// it is meant to be) blows the budget almost immediately.
  static const int _kMaxCachedRadii = 24;

  /// Per-radius painter memo.
  ///
  /// [NeumorphicInset] is used across the whole app, so this removes both the
  /// painter and its three Paints from the per-build allocation path. Returning
  /// the SAME instance for a given radius is also strictly fewer repaints:
  /// `RenderCustomPaint`'s `painter` setter short-circuits when the new painter
  /// is equal to the old one, so an unchanged radius no longer even reaches
  /// [shouldRepaint].
  static final Map<double, _InsetShadowPainter> _painterCache =
      <double, _InsetShadowPainter>{};

  /// Returns the shared painter for [radius], creating it on first use.
  static _InsetShadowPainter forRadius(double radius) {
    assert(
      _painterCache.containsKey(radius) ||
          _painterCache.length < _kMaxCachedRadii,
      '_InsetShadowPainter._painterCache grew past $_kMaxCachedRadii entries. '
      'It is keyed by radius, and every NeumorphicInset call site is expected '
      'to pass a compile-time constant (a VelvetRadii token or a local const), '
      'so this means a computed / layout-derived radius is now reaching it — '
      'which would make this cache an unbounded leak instead of the fixed '
      'table it is meant to be. Either route the caller through a token or, '
      'if the new radii are genuinely a small fixed set, raise '
      '_kMaxCachedRadii.',
    );
    return _painterCache.putIfAbsent(
      radius,
      () => _InsetShadowPainter._(radius: radius),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final RRect rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas
      ..save()
      ..clipRRect(rrect);

    // Dark inner shadow from the top-left.
    canvas.drawRRect(rrect.shift(const Offset(-5, -5)).inflate(0), _dark);

    // Light inner shadow from the bottom-right (drawn as an inverse stroke).
    canvas.drawRRect(rrect.shift(const Offset(5, 5)).inflate(0), _light);

    // Re-fill the centre with the base tone so only the rim glows remain.
    canvas.drawRRect(rrect.deflate(4), _fill);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetShadowPainter oldDelegate) =>
      oldDelegate.radius != radius;
}

/// A recessed soft well. Wraps any [child] (typically a text field) in the
/// inset neumorphic treatment, optionally drawing a camel focus ring so the
/// otherwise low-contrast field has a clearly visible focused state.
class NeumorphicInset extends StatelessWidget {
  const NeumorphicInset({
    super.key,
    required this.child,
    this.radius = VelvetRadii.field,
    this.focused = false,
    this.hasError = false,
    this.boundary = true,
    this.animatedRing = true,
    this.ringOverlay = false,
  }) : assert(
         animatedRing || (!focused && !hasError),
         'NeumorphicInset(animatedRing: false) draws the ring without a '
         'transition, so it may only be used where `focused` and `hasError` '
         'are compile-time false for the widget\'s whole lifetime.',
       );

  final Widget child;
  final double radius;
  final bool focused;
  final bool hasError;

  /// Whether this well isolates itself in its own compositing layer.
  ///
  /// ADDITIVE and optional: `true` — the value every pre-existing caller
  /// passes by omission — keeps the [RepaintBoundary] this widget has always
  /// wrapped itself in, so nothing that ships today changes by a pixel or by
  /// a layer.
  ///
  /// Pass `false` from a caller that is decorative and static: a boundary
  /// only pays for itself when the subtree repaints independently of its
  /// parent, and a badge whose pixels never change on their own just adds a
  /// layer (and a nested one, when the caller already sits inside a
  /// boundary — backlog row 245's original case). [RoleChip] passes `false`;
  /// text fields, tappable tiles and anything animating keep the default.
  final bool boundary;

  /// Whether the focus/error ring CROSS-FADES rather than appearing instantly.
  ///
  /// ADDITIVE and optional: `true` — the value every pre-existing caller
  /// passes by omission — keeps the [AnimatedContainer] and its 180 ms
  /// transition, so every field, toggle and tile that can gain a ring behaves
  /// exactly as it always has.
  ///
  /// `false` swaps in a plain [DecoratedBox]. The rendered pixels are
  /// identical for a ringless well (a `width: 0` transparent border
  /// contributes no padding and paints nothing), but the widget sheds an
  /// [AnimationController] and its [Ticker] — 200 of each on a full invite
  /// history, for a ring that chip can never show.
  ///
  /// It is a CONSTRUCTION-TIME choice, never a runtime one: flipping this
  /// between builds would swap the widget type at that position and re-inflate
  /// the whole subtree (dropping a focused field's `EditableText` state), so
  /// the constructor asserts the ring inputs are const-false instead of the
  /// build method deciding for itself.
  final bool animatedRing;

  /// Paints the focus / error ring OVER the well instead of as a border, so
  /// the ring never adds layout size (a border pads the box by its width).
  /// For a well that must keep an exact height, e.g. a field replacing a line
  /// of text (phase 472 D4.3). False = the ring is a border, unchanged.
  final bool ringOverlay;

  @override
  Widget build(BuildContext context) {
    final Color? ringColor = hasError
        ? BrandColors.error
        : focused
        ? BrandColors.accent
        : null;

    final Border ring = Border.all(
      color: ringColor ?? Colors.transparent,
      width: ringColor == null ? 0 : 2,
    );
    final BoxDecoration decoration = BoxDecoration(
      color: BrandColors.base,
      borderRadius: BorderRadius.circular(radius),
      border: ringOverlay ? null : ring,
    );
    final BoxDecoration? overlay = ringOverlay
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: ring,
          )
        : null;
    final Widget painted = CustomPaint(
      // Shared per-radius instance — see [_InsetShadowPainter.forRadius].
      // Identical pixels to the previous per-build construction; only the
      // allocation (and the redundant repaint) goes away.
      painter: _InsetShadowPainter.forRadius(radius),
      child: child,
    );

    final Widget well = animatedRing
        ? AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            decoration: decoration,
            foregroundDecoration: overlay,
            child: painted,
          )
        : DecoratedBox(
            decoration: decoration,
            child: overlay == null
                ? painted
                : DecoratedBox(
                    decoration: overlay,
                    position: DecorationPosition.foreground,
                    child: painted,
                  ),
          );

    return boundary ? RepaintBoundary(child: well) : well;
  }
}

/// A labelled neumorphic text field built on the inset treatment. Always shows
/// a visible label above the field (never placeholder-only) and renders inline
/// error text with an icon below the well when [errorText] is provided.
class NeumorphicTextField extends StatefulWidget {
  // Not `const`: the constructor body runs an assert that calls List.any(),
  // which is a runtime expression and is therefore incompatible with const
  // constructors in Dart.  All call sites that used `const NeumorphicTextField`
  // will continue to work — Dart simply evaluates the widget at runtime.
  NeumorphicTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hintText,
    this.keyboardType,
    this.textInputAction,
    this.obscureToggle = false,
    this.toggleKey,
    this.prefixIcon,
    this.errorText,
    this.helperText,
    this.maxLength,
    this.inputFormatters,
    this.autofillHints,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
    this.enabled = true,
    this.enableSuggestions,
    this.autocorrect,
    this.enableIMEPersonalizedLearning,
    this.compact = false,
    this.textStyle,
  }) {
    // Development-time contract: if the caller passes password-typed autofill
    // hints (AutofillHints.password / .newPassword) without also setting
    // obscureToggle:true, the OS suggestion strip above the keyboard will show
    // the password as plain text.  This assert fires in debug mode only — it is
    // a programming error, not a runtime failure.
    assert(
      autofillHints == null ||
          obscureToggle ||
          !autofillHints!.any(
            (h) =>
                h == AutofillHints.password || h == AutofillHints.newPassword,
          ),
      'NeumorphicTextField: pass obscureToggle: true when using password autofillHints',
    );
  }

  final String label;
  final TextEditingController controller;
  final String? hintText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureToggle;

  /// Optional stable key for the visibility-toggle [IconButton] rendered when
  /// [obscureToggle] is true. When null the auto-generated
  /// `ValueKey<String>('${label}_toggle')` is used (existing behaviour).
  final Key? toggleKey;

  final Widget? prefixIcon;
  final String? errorText;
  final String? helperText;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final List<String>? autofillHints;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  /// Override keyboard suggestions. When [obscureToggle] is true, defaults to
  /// `false` (MASVS-PLATFORM MS-8 — prevents IME from learning password input).
  final bool? enableSuggestions;

  /// Override autocorrect. When [obscureToggle] is true, defaults to `false`.
  final bool? autocorrect;

  /// Override IME personalised learning. When [obscureToggle] is true, defaults
  /// to `false` (MASVS-PLATFORM MS-8).
  final bool? enableIMEPersonalizedLearning;

  /// Inline (dense) variant that takes the place of a line of text (phase
  /// 472 D4.3 — a card title edited in place): no visible [label] (it stays
  /// the field's semantics label), no fixed [VelvetSizes.field] height and
  /// zero vertical content padding, so the inset is exactly one [textStyle]
  /// line tall. False = the labelled 54 dp field, unchanged.
  final bool compact;

  /// Input text style; null = [VelvetText.input]. The hint uses it too, in
  /// the placeholder colour. Pair with [compact] to match the line replaced.
  final TextStyle? textStyle;

  @override
  State<NeumorphicTextField> createState() => _NeumorphicTextFieldState();
}

class _NeumorphicTextFieldState extends State<NeumorphicTextField> {
  // Phase 2.17 fix P1-1: hoisted to avoid a .copyWith() allocation per build.
  // VelvetText.input() already carries FontWeight.w600 — omit it here.
  static final TextStyle _hintStyle = VelvetText.input().copyWith(
    color: BrandColors.placeholder,
  );

  // Hoisted to avoid TextStyle allocation on every keystroke.
  static final TextStyle _errorFeedbackStyle = VelvetText.feedback(
    BrandColors.error,
  );
  static final TextStyle _mutedFeedbackStyle = VelvetText.feedback(
    BrandColors.muted,
  );
  static final TextStyle _labelStyle = VelvetText.label();

  /// The placeholder-coloured hint for a caller [NeumorphicTextField.textStyle],
  /// derived once per style instance instead of a `.copyWith()` per build.
  TextStyle? _hintSource;
  TextStyle? _derivedHint;

  TextStyle get _effectiveHintStyle {
    final TextStyle? source = widget.textStyle;
    if (source == null) return _hintStyle;
    final TextStyle? cached = _derivedHint;
    if (cached != null && identical(source, _hintSource)) return cached;
    _hintSource = source;
    return _derivedHint = source.copyWith(color: BrandColors.placeholder);
  }

  late final FocusNode _focusNode;
  // Cached once in initState — widget.prefixIcon is set at construction time
  // and never changes, so evaluating it once avoids a conditional per build.
  late final EdgeInsets _contentPadding;
  bool _obscured = true;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.addListener(_onFocusChange);
    _contentPadding = widget.compact
        ? const EdgeInsets.symmetric(horizontal: VelvetSpacing.sm)
        : EdgeInsets.symmetric(
            horizontal: widget.prefixIcon == null
                ? VelvetSpacing.md
                : VelvetSpacing.sm,
            vertical: VelvetSpacing.md,
          );
  }

  void _onFocusChange() {
    if (!mounted) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  /// The compact variant has no visible label; it stays the field's
  /// accessible name. The labelled field is returned untouched.
  Widget _labelled(Widget field) =>
      widget.compact ? Semantics(label: widget.label, child: field) : field;

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    if (widget.focusNode == null) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool hasError = widget.errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (!widget.compact)
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: VelvetSpacing.sm),
            child: Text(widget.label, style: _labelStyle),
          ),
        NeumorphicInset(
          focused: _focused,
          hasError: hasError,
          // Compact: the ring must not pad the one-line well.
          ringOverlay: widget.compact,
          child: SizedBox(
            height: widget.compact ? null : VelvetSizes.field,
            child: Row(
              children: <Widget>[
                if (widget.prefixIcon != null) ...<Widget>[
                  const SizedBox(width: VelvetSpacing.md),
                  IconTheme(
                    data: const IconThemeData(
                      color: BrandColors.muted,
                      size: 20,
                    ),
                    child: widget.prefixIcon!,
                  ),
                ],
                Expanded(
                  child: _labelled(
                    TextField(
                      controller: widget.controller,
                      focusNode: _focusNode,
                      enabled: widget.enabled,
                      keyboardType: widget.keyboardType,
                      textInputAction: widget.textInputAction,
                      obscureText: widget.obscureToggle && _obscured,
                      // MASVS-PLATFORM MS-8: when this is a password field
                      // (obscureToggle:true), suppress IME learning, suggestions,
                      // and autocorrect by default to prevent keyboard apps from
                      // reading the input stream. Callers may override explicitly.
                      enableSuggestions: widget.obscureToggle
                          ? (widget.enableSuggestions ?? false)
                          : (widget.enableSuggestions ?? true),
                      autocorrect: widget.obscureToggle
                          ? (widget.autocorrect ?? false)
                          : (widget.autocorrect ?? true),
                      enableIMEPersonalizedLearning: widget.obscureToggle
                          ? (widget.enableIMEPersonalizedLearning ?? false)
                          : (widget.enableIMEPersonalizedLearning ?? true),
                      // MASVS-STORAGE MS-2: disable text selection on obscured
                      // fields so users cannot copy the visible ciphertext dots
                      // into a clipboard snoop. Callers that need selection (e.g.
                      // a "show password" toggle already visible) pass
                      // enableInteractiveSelection explicitly.
                      enableInteractiveSelection: widget.obscureToggle
                          ? (widget.obscureToggle && _obscured ? false : true)
                          : true,
                      maxLength: widget.maxLength,
                      inputFormatters: widget.inputFormatters,
                      autofillHints: widget.autofillHints,
                      onSubmitted: widget.onSubmitted,
                      onChanged: widget.onChanged,
                      style: widget.textStyle ?? VelvetText.input(),
                      cursorColor: BrandColors.accent,
                      decoration: InputDecoration(
                        counterText: '',
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: widget.hintText,
                        hintStyle: _effectiveHintStyle,
                        contentPadding: _contentPadding,
                      ),
                    ),
                  ),
                ),
                if (widget.obscureToggle)
                  Semantics(
                    button: true,
                    label: _obscured ? 'Показати пароль' : 'Сховати пароль',
                    child: IconButton(
                      key:
                          widget.toggleKey ??
                          ValueKey<String>('${widget.label}_toggle'),
                      onPressed: () => setState(() => _obscured = !_obscured),
                      icon: Icon(
                        _obscured
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: BrandColors.muted,
                        size: 20,
                      ),
                      tooltip: _obscured ? 'Показати пароль' : 'Сховати пароль',
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: VelvetSpacing.sm),
            child: Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.error_outline,
                    size: 15,
                    color: BrandColors.error,
                  ),
                  const SizedBox(width: VelvetSpacing.xs + 2),
                  Expanded(
                    child: Text(widget.errorText!, style: _errorFeedbackStyle),
                  ),
                ],
              ),
            ),
          )
        else if (widget.helperText != null)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: VelvetSpacing.sm),
            child: Text(widget.helperText!, style: _mutedFeedbackStyle),
          ),
      ],
    );
  }
}

/// The primary CTA — a camel/mocha-filled extruded pill that depresses (scales
/// + loses its raised shadow) on press for tactile feedback. This is the single
/// canonical primary button used on every screen of the flow.
class NeumorphicButton extends StatefulWidget {
  const NeumorphicButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.onPressedAsync,
    this.fitLabel = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  /// SINGLE-FLIGHT async action. When set, the button holds its own busy
  /// flag — set synchronously on the tap, BEFORE the action runs — shows the
  /// [loading] visual while the returned future is pending, and ignores
  /// every tap until it completes. Unlike [loading] / a null [onPressed]
  /// (which only bite after the next rebuild), this holds for taps landing
  /// in the same frame. Takes precedence over [onPressed]; null (the
  /// default) keeps the button exactly as before.
  final Future<void> Function()? onPressedAsync;

  /// `true`: 16 dp side padding and the icon + label scale down together to
  /// stay whole on a narrow screen / large text. `false` (default): unchanged
  /// (the label ellipsises).
  final bool fitLabel;

  @override
  State<NeumorphicButton> createState() => _NeumorphicButtonState();
}

class _NeumorphicButtonState extends State<NeumorphicButton> {
  // Hoisted to avoid re-allocation on every build; VelvetRadii.button is a
  // compile-time constant so the whole BorderRadius can be const.
  static const BorderRadius _buttonRadius = BorderRadius.all(
    Radius.circular(VelvetRadii.button),
  );

  // Disabled CTA text style — BrandColors.white (0xFFF5EDE0) at alpha 0.55
  // (0x8C = 140 ≈ 0.55 × 255). Static so copyWith() runs only once.
  static final TextStyle _ctaDisabledStyle = VelvetText.cta().copyWith(
    color: const Color(0x8CF5EDE0),
  );

  // Hoisted: BrandColors.white (0xFFF5EDE0) at alpha 55% (0x8C = round(0.55 × 255)).
  // Avoids allocating a Color on every button rebuild when disabled.
  static const Color _ctaIconDisabledColor = Color(0x8CF5EDE0);

  bool _pressed = false;

  /// Single-flight busy flag for [NeumorphicButton.onPressedAsync].
  bool _busy = false;

  bool get _loading => widget.loading || _busy;

  bool get _enabled =>
      (widget.onPressed != null || widget.onPressedAsync != null) && !_loading;

  // ASYNC path only — a plain [onPressed] is invoked synchronously from the
  // gesture callback (see `_handleTapUp`), so a sync throw still reaches the
  // gesture recognizer's own `FlutterError.reportError`, exactly as before
  // `onPressedAsync` existed. This future is not awaited by the gesture: an
  // error the async action throws (sync or async) is caught here and
  // reported through [FlutterError.reportError] explicitly — otherwise it
  // would surface as an unhandled zone error — and the button re-enables.
  Future<void> _fire(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e, st) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: st,
          library: 'NeumorphicButton',
          context: ErrorDescription('while running onPressedAsync'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _handleTapUp(TapUpDetails _) {
    setState(() => _pressed = false);
    final Future<void> Function()? action = widget.onPressedAsync;
    if (action == null) {
      // Synchronous, un-wrapped — identical to the pre-`onPressedAsync` path.
      widget.onPressed?.call();
      return;
    }
    unawaited(_fire(action));
  }

  /// Icon + label. In the [NeumorphicButton.fitLabel] branch the label is a
  /// plain `Text`: a `Flexible` inside a `FittedBox` throws.
  Widget _content() {
    // Spoken by the button's own Semantics label.
    final Widget text = ExcludeSemantics(
      child: Text(
        widget.label,
        overflow: TextOverflow.ellipsis,
        // Phase 2.17 fix P1-3: zero-allocation on the enabled path —
        // VelvetText.cta() already carries color: BrandColors.white so no
        // copyWith needed. Disabled style cached in _ctaDisabledStyle.
        style: _enabled ? VelvetText.cta() : _ctaDisabledStyle,
      ),
    );
    final Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.icon != null) ...<Widget>[
          Icon(
            widget.icon,
            color: _enabled ? BrandColors.white : _ctaIconDisabledColor,
            size: 20,
          ),
          const SizedBox(width: VelvetSpacing.sm),
        ],
        if (widget.fitLabel) text else Flexible(child: text),
      ],
    );
    if (!widget.fitLabel) return row;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
      child: FittedBox(fit: BoxFit.scaleDown, child: row),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Phase 2.17 fix P1-2: isolate press-animation repaints from parent scroll.
    return RepaintBoundary(
      child: Semantics(
        button: true,
        enabled: _enabled,
        label: widget.label,
        child: GestureDetector(
          onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
          onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
          onTapUp: _enabled ? _handleTapUp : null,
          child: AnimatedScale(
            scale: _pressed ? 0.97 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: VelvetSizes.cta,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    BrandColors.accentLatte,
                    BrandColors.accentDeep,
                  ],
                ),
                borderRadius: _buttonRadius,
                boxShadow: _pressed || !_enabled
                    ? null
                    : VelvetShadows.extrudedButtonAccent,
              ),
              child: ClipRRect(
                borderRadius: _buttonRadius,
                child: Stack(
                  children: <Widget>[
                    // Label / spinner layer.
                    Center(
                      child: _loading
                          ? SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: _enabled
                                    ? BrandColors.white
                                    : _ctaIconDisabledColor,
                              ),
                            )
                          : _content(),
                    ),
                    // Inner bevel overlay — white sheen top-left → transparent
                    // mid → dark veil bottom-right. Only visible in the resting
                    // enabled state; hidden when pressed so the flat look sells
                    // the "depressed" feel.
                    if (!_pressed && _enabled)
                      const Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: <Color>[
                                  Color(0x47FFFFFF), // white @ 0.28 (71/255)
                                  Colors.transparent,
                                  Color(0x24000000), // black @ 0.14 (36/255)
                                ],
                                stops: <double>[0.0, 0.45, 1.0],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable extruded tile (role-selection rows). Depresses to an inset look
/// when [selected], giving a clear pressed-in active state.
class NeumorphicTile extends StatelessWidget {
  const NeumorphicTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
  });

  // Cached subtitle style — body at 13 px. Static so copyWith() runs once.
  static final TextStyle _subtitleStyle = VelvetText.body().copyWith(
    fontSize: 13,
  );

  // Hoisted: VelvetRadii.field is a compile-time constant so the BorderRadius
  // can be static const, avoiding an allocation per build for the icon container.
  static const BorderRadius _iconContainerRadius = BorderRadius.all(
    Radius.circular(VelvetRadii.field),
  );

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.md,
        vertical: VelvetSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          Container(
            height: 44,
            width: 44,
            decoration: BoxDecoration(
              color: BrandColors.base,
              borderRadius: _iconContainerRadius,
              boxShadow: selected ? null : VelvetShadows.extrudedSmall,
            ),
            child: Icon(
              icon,
              color: selected ? BrandColors.accent : BrandColors.textSecondary,
              size: 24,
            ),
          ),
          const SizedBox(width: VelvetSpacing.md),
          Expanded(
            // Spoken by the tile's own Semantics label.
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: VelvetText.subheading()),
                  const SizedBox(height: 2),
                  Text(subtitle, style: _subtitleStyle),
                ],
              ),
            ),
          ),
          const SizedBox(width: VelvetSpacing.sm),
          Icon(
            selected ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
            color: selected ? BrandColors.accent : BrandColors.faint,
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $subtitle',
      child: GestureDetector(
        onTap: onTap,
        child: NeumorphicCard(
          padding: EdgeInsets.zero,
          shadows: selected ? const <BoxShadow>[] : VelvetShadows.extrudedCard,
          child: selected
              ? NeumorphicInset(radius: VelvetRadii.card, child: content)
              : content,
        ),
      ),
    );
  }
}

/// Letter-by-letter reveal of the "beautica" wordmark.
///
/// Each letter fades in (opacity 0 → 1) and slides up
/// (Offset(0, 0.3) → Offset.zero) over [perLetterDurationMs] ms, staggered by
/// [perLetterDelayMs] ms (default 250 / 90 → 880 ms total for 8 letters).
/// The animation is driven by an externally-owned [AnimationController] —
/// this widget never disposes it.
///
/// Accessibility: the enclosing [VelvetLogo] already provides a
/// `Semantics(label: 'beautica', image: true)` ancestor node; no additional
/// [Semantics] wrapper is added here to avoid a double-announce on TalkBack.
class AnimatedWordmark extends StatefulWidget {
  const AnimatedWordmark({
    super.key,
    required this.controller,
    this.text = 'beautica',
    this.startDelayMs = 0,
    this.perLetterDelayMs = 90,
    this.perLetterDurationMs = 250,
    this.fontSize = 14,
  });

  /// The [AnimationController] whose [duration] must be at least
  /// [startDelayMs] + ([text.length] − 1) × [perLetterDelayMs] +
  /// [perLetterDurationMs] milliseconds (default 880 ms for 8 letters).
  /// The controller is owned by the caller — [AnimatedWordmark] never
  /// disposes it.
  final AnimationController controller;

  /// The word to animate. Each character becomes one animated [Text] widget.
  final String text;

  /// Milliseconds before the first letter starts animating.
  final int startDelayMs;

  /// Stagger delay between consecutive letters, in milliseconds.
  final int perLetterDelayMs;

  /// Duration of the per-letter fade+slide animation, in milliseconds.
  final int perLetterDurationMs;

  /// Font size passed to [VelvetText.wordmark] via [TextStyle.copyWith].
  /// Defaults to 14, matching the static wordmark. Splash screen passes 17.
  final double fontSize;

  @override
  State<AnimatedWordmark> createState() => _AnimatedWordmarkState();
}

class _AnimatedWordmarkState extends State<AnimatedWordmark> {
  /// The [CurvedAnimation] instances — one per letter — are tracked here so
  /// they can be disposed in [dispose] / [didUpdateWidget]. Each removes its
  /// listener from the parent [AnimationController] when disposed, preventing
  /// the leak that fires Flutter debug-mode animation assertions.
  late List<CurvedAnimation> _curves;
  late List<Animation<double>> _opacities;
  late List<Animation<Offset>> _slides;
  late TextStyle _style;

  void _initAnimations() {
    final int totalMs = widget.controller.duration?.inMilliseconds ?? 880;
    _curves = <CurvedAnimation>[];
    _opacities = <Animation<double>>[];
    _slides = <Animation<Offset>>[];
    _style = VelvetText.wordmark().copyWith(fontSize: widget.fontSize);

    for (int i = 0; i < widget.text.length; i++) {
      final int startMs = widget.startDelayMs + i * widget.perLetterDelayMs;
      final int endMs = startMs + widget.perLetterDurationMs;

      final CurvedAnimation curved = CurvedAnimation(
        parent: widget.controller,
        curve: Interval(
          (startMs / totalMs).clamp(0.0, 1.0),
          (endMs / totalMs).clamp(0.0, 1.0),
          curve: Curves.easeOut,
        ),
      );
      _curves.add(curved);

      // Approved design: letters fade in (0 → 1) and slide up
      // (Offset(0, 0.3) → Offset.zero) over the per-letter interval.
      _opacities.add(Tween<double>(begin: 0.0, end: 1.0).animate(curved));
      _slides.add(
        Tween<Offset>(
          begin: const Offset(0, 0.3),
          end: Offset.zero,
        ).animate(curved),
      );
    }
  }

  void _disposeAnimations() {
    for (final CurvedAnimation c in _curves) {
      c.dispose();
    }
    _curves = <CurvedAnimation>[];
    _opacities = <Animation<double>>[];
    _slides = <Animation<Offset>>[];
  }

  @override
  void initState() {
    super.initState();
    _initAnimations();
  }

  @override
  void didUpdateWidget(covariant AnimatedWordmark oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-create animations whenever any parameter that affects the curve
    // intervals or style changes, including a new controller reference.
    if (oldWidget.controller != widget.controller ||
        oldWidget.text != widget.text ||
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.startDelayMs != widget.startDelayMs ||
        oldWidget.perLetterDelayMs != widget.perLetterDelayMs ||
        oldWidget.perLetterDurationMs != widget.perLetterDurationMs) {
      _disposeAnimations();
      _initAnimations();
    }
  }

  @override
  void dispose() {
    // Dispose the CurvedAnimations we own. The AnimationController is owned
    // by the caller (e.g. SplashScreen) and must NOT be disposed here.
    _disposeAnimations();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < widget.text.length; i++) {
      children.add(
        // dim-decorative: wordmark per-letter entrance; 1 at rest
        FadeTransition(
          opacity: _opacities[i],
          child: SlideTransition(
            position: _slides[i],
            child: Text(widget.text[i], style: _style),
          ),
        ),
      );
    }

    // No Semantics wrapper here — the enclosing VelvetLogo already provides
    // Semantics(label: 'beautica', image: true). Adding one here would cause
    // TalkBack to announce "beautica" twice (LOW-3 double-announce fix).
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: children,
    );
  }
}

/// The Velvet "B" logo pillow + lowercase `beautica` wordmark.
///
/// By default renders a static wordmark ([Text]). When [animationController]
/// is supplied, the wordmark is replaced by an [AnimatedWordmark] that reveals
/// the letters one-by-one. When [showWordmark] is false, the wordmark slot is
/// omitted entirely (used by the Lottie splash path, where the Lottie file
/// renders its own wordmark adjacent to the B pillow).
///
/// The optional [tileSize], [markFontSize], and [wordmarkFontSize] parameters
/// allow the splash screen to render a slightly larger logo without affecting
/// any other call site. All params have defaults that exactly reproduce the
/// original two-param behaviour (`VelvetLogo()` and `VelvetLogo(compact: true)`
/// are unaffected).
class VelvetLogo extends StatelessWidget {
  const VelvetLogo({
    super.key,
    this.compact = false,
    this.animationController,
    this.tileSize,
    this.markFontSize = 36,
    this.wordmarkFontSize = 14,
    this.showWordmark = true,
  });

  final bool compact;

  /// When non-null, an [AnimatedWordmark] is rendered instead of the static
  /// wordmark [Text]. The controller must be started by the caller.
  /// Ignored when [showWordmark] is false.
  final AnimationController? animationController;

  /// Overrides the default tile dimension (`compact ? 72 : VelvetSizes.logoTile`).
  /// Used by the splash screen to render a slightly larger pillow.
  final double? tileSize;

  /// Font size of the "B" glyph inside the logo pillow. Defaults to 36.
  final double markFontSize;

  /// Font size forwarded to [AnimatedWordmark] (or applied to the static
  /// wordmark via [TextStyle.copyWith]). Defaults to 14 (= VelvetText.wordmark()).
  final double wordmarkFontSize;

  /// Whether to render the "beautica" wordmark below the B pillow. Defaults
  /// to true (existing behaviour). The Lottie splash path passes false so the
  /// Lottie animation can supply its own wordmark; the B pillow alone is
  /// rendered here and the Lottie widget sits adjacent in the parent column.
  final bool showWordmark;

  // Hoisted: VelvetRadii.logoTile is a compile-time constant so the whole
  // BorderRadius can be a static const, avoiding an allocation per build.
  static const BorderRadius _logoTileRadius = BorderRadius.all(
    Radius.circular(VelvetRadii.logoTile),
  );

  // Fix 3 (PERF MEDIUM-2): pre-computed styles for the two known font sizes so
  // build() never calls copyWith() on every rebuild. The defaults (36 / 14) are
  // the only values used across all current call sites.
  static final TextStyle _markDefaultStyle = VelvetText.heading().copyWith(
    fontSize: 36,
    color: BrandColors.accentLogo,
    fontWeight: FontWeight.w700,
  );
  static final TextStyle _wordmarkDefaultStyle = VelvetText.wordmark().copyWith(
    fontSize: 14,
  );

  @override
  Widget build(BuildContext context) {
    final double tile = tileSize ?? (compact ? 72 : VelvetSizes.logoTile);

    // Fix 3: select the cached style when the font size matches the default;
    // fall back to copyWith only when a non-default size is explicitly passed.
    final TextStyle markStyle = markFontSize == 36
        ? _markDefaultStyle
        : VelvetText.heading().copyWith(
            fontSize: markFontSize,
            color: BrandColors.accentLogo,
            fontWeight: FontWeight.w700,
          );

    final Widget? wordmark = !showWordmark
        ? null
        : animationController != null
        ? AnimatedWordmark(
            controller: animationController!,
            fontSize: wordmarkFontSize,
          )
        : Text(
            'beautica',
            style: wordmarkFontSize == 14
                ? _wordmarkDefaultStyle
                : VelvetText.wordmark().copyWith(fontSize: wordmarkFontSize),
          );

    return Semantics(
      label: 'beautica',
      image: true,
      child: Column(
        children: <Widget>[
          Container(
            key: const Key('velvet_logo_pillow'),
            height: tile,
            width: tile,
            decoration: const BoxDecoration(
              color: BrandColors.base,
              borderRadius: _logoTileRadius,
              boxShadow: VelvetShadows.extrudedSmall,
            ),
            child: Center(child: Text('B', style: markStyle)),
          ),
          if (wordmark != null) ...<Widget>[
            const SizedBox(height: VelvetSpacing.md),
            wordmark,
          ],
        ],
      ),
    );
  }
}

/// Standardised brand header used at the top of EVERY auth screen so the logo
/// sits at an identical position with equal top spacing everywhere. It pairs a
/// fixed top inset with the compact [VelvetLogo] and a fixed gap below, so the
/// monogram + wordmark never shift vertically or horizontally between screens.
class VelvetHeader extends StatelessWidget {
  const VelvetHeader({super.key});

  /// Top spacing above the logo — identical on every screen.
  static const double topSpacing = VelvetSpacing.sm;

  /// Gap below the logo before screen content begins — identical everywhere.
  static const double bottomSpacing = VelvetSpacing.xl;

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: <Widget>[
        SizedBox(height: topSpacing),
        VelvetLogo(compact: true),
        SizedBox(height: bottomSpacing),
      ],
    );
  }
}

/// A subtle inset "back" affordance used in app bars across the flow.
class NeumorphicIconButton extends StatelessWidget {
  const NeumorphicIconButton({
    super.key,
    this.icon,
    this.iconWidget,
    required this.onTap,
    required this.semanticLabel,
    this.enabled = true,
    this.faceSize,
    this.label,
    this.outlined = false,
    this.flat = false,
  }) : assert(
         icon != null || iconWidget != null,
         'NeumorphicIconButton: supply either an `icon` (IconData) or an '
         '`iconWidget` (e.g. AppIcon) — both null renders nothing.',
       ),
       assert(
         faceSize == null || (faceSize > 0 && faceSize <= extent),
         'NeumorphicIconButton.faceSize must be in (0, extent].',
       ),
       assert(
         label == null || faceSize == null,
         'NeumorphicIconButton: `label` (the wide pill) and `faceSize` (the '
         'dense reduced face) are mutually exclusive.',
       );

  /// Optional VISIBLE text rendered beside the glyph (additive, Phase 24.1a —
  /// the owner master-mode «‹ Салон» back affordance). Non-null turns the
  /// square face into a pill: the same raised decoration, [extent] high, width
  /// intrinsic (icon + [VelvetSpacing.xs] + label, padded [VelvetSpacing.md]
  /// horizontally). The visible text is excluded from semantics — the screen
  /// reader announces [semanticLabel] once.
  ///
  /// `null` (every pre-existing call site) emits the byte-identical square
  /// tree this button shipped with.
  final String? label;

  /// `true`: a flat face with the wash and stroke of `HubOutlineButton`
  /// instead of the raised shadow pair, for a control on a tile that is itself
  /// raised (phase 697). Ignored by the [label] pill. `false` = unchanged.
  final bool outlined;

  /// ADDITIVE (phase 759): `true` → only the glyph, with no raised face behind
  /// it; the tap target is unchanged. Ignored by the [label] pill. `false` =
  /// unchanged.
  final bool flat;

  static final BoxDecoration _outlinedFace = BoxDecoration(
    color: BrandColors.white.withValues(alpha: 0.4),
    borderRadius: _buttonRadius,
    border: Border.all(color: BrandColors.accentDeep.withValues(alpha: 0.45)),
  );

  /// Visible diameter of the raised face, for a DENSE row that cannot afford a
  /// 48 dp button (additive, Phase 363 notification row). The TAP TARGET stays
  /// the full [extent] × [extent] box — the smaller face is centred inside it
  /// — so the control keeps its accessible hit area.
  ///
  /// `null` (every pre-existing call site) emits the byte-identical tree this
  /// button shipped with: a [extent]-sized face and no extra wrapper.
  final double? faceSize;

  /// Material glyph rendered as the button face. Ignored when [iconWidget] is
  /// provided. One of [icon] / [iconWidget] must be non-null.
  final IconData? icon;

  /// Custom child rendered as the button face — e.g. an [AppIcon] SVG. When
  /// non-null it takes precedence over [icon]; the caller owns its size/tint.
  final Widget? iconWidget;

  final VoidCallback onTap;
  final String semanticLabel;

  /// Phase 21.14 — `false` renders the button as PRESENT BUT NOT YET
  /// AVAILABLE, the exact convention [SettingsRow]'s own `enabled` parameter
  /// established (`lib/features/master/presentation/widgets/settings_row.dart`):
  /// dimmed to 0.6, taps absorbed, and `Semantics(enabled: false)` so a screen
  /// reader announces it as unavailable rather than letting a tap fall
  /// silently on the floor. Geometry is untouched — the button occupies
  /// exactly the same 48×48 box it does when enabled, so a disabled trailing
  /// action never shifts the top bar's title.
  ///
  /// The dim reads as DISABLED and not as PRESSED because a pressed
  /// neumorphic surface in this design system is signalled by REMOVING the
  /// shadow pair (see [NeumorphicButton] / [SettingsRow]), not by lowering
  /// opacity: at 0.6 the raised light/dark shadow pair is still present and
  /// still offset, so the extrusion survives.
  ///
  /// It exists for the `tune_rounded` action on `OwnerOwnProfileScreen`, whose
  /// destination (the Phase 21.15 Owner Settings Hub) is unbuilt — the control
  /// must be visibly inert, never a dead tap or a fake route.
  ///
  /// Defaults to `true`, and the `true` branch emits the byte-identical widget
  /// tree this button shipped with before this parameter existed, so every
  /// pre-existing call site renders and behaves EXACTLY as before.
  final bool enabled;

  /// Fixed square extent of the button (width == height). Exposed so callers
  /// that lay this button out alongside shorter siblings (e.g. the CLIENT top
  /// bar's bell) can pin their own cross-axis height to the burger extent and
  /// avoid a vertical jump when the burger is conditionally absent.
  static const double extent = 48;

  /// Maximum width of the labelled pill face ([label] non-null): three
  /// [extent]s. A longer label ellipsises instead of overflowing. Sized so the
  /// longest label in use («Салон», ≈ 132 dp at 2.0× text scale) never
  /// truncates.
  static const double labelMaxWidth = 3 * extent;

  // Hoisted: VelvetRadii.field is a compile-time constant so the BorderRadius
  // can be static const, avoiding an allocation per build.
  static const BorderRadius _buttonRadius = BorderRadius.all(
    Radius.circular(VelvetRadii.field),
  );

  @override
  Widget build(BuildContext context) {
    final double? small = faceSize;
    final String? text = label;
    final Widget raised = text != null
        ? _labelledFace(text)
        : Container(
            height: small ?? extent,
            width: small ?? extent,
            decoration: flat
                ? const BoxDecoration(color: Colors.transparent)
                : outlined
                ? _outlinedFace
                : const BoxDecoration(
                    color: BrandColors.base,
                    borderRadius: _buttonRadius,
                    boxShadow: VelvetShadows.extrudedSmall,
                  ),
            child:
                iconWidget ??
                Icon(icon, color: BrandColors.textSecondary, size: 22),
          );
    // A reduced face keeps the full 48 dp hit box. The transparent
    // `ColoredBox` is hit-opaque, so the margin around the face is tappable
    // too (the GestureDetector below defers to its child).
    final Widget face = small == null
        ? raised
        : ColoredBox(
            color: Colors.transparent,
            child: SizedBox(
              height: extent,
              width: extent,
              child: Center(child: raised),
            ),
          );

    // The `enabled` branch is deliberately additive-by-omission: when enabled
    // (the default) NO extra wrapper is inserted, so the tree is identical to
    // what every existing call site — and every existing golden — already
    // renders. Only the disabled branch adds the dim/absorb layers.
    if (enabled) {
      return Semantics(
        button: true,
        label: semanticLabel,
        child: GestureDetector(onTap: onTap, child: face),
      );
    }

    return Semantics(
      button: true,
      enabled: false,
      label: semanticLabel,
      child: AbsorbPointer(
        // dim-gated: test/core/widgets/neumorphic_test.dart
        child: Opacity(
          opacity: 0.6,
          child: GestureDetector(onTap: onTap, child: face),
        ),
      ),
    );
  }

  /// The labelled pill face — same raised decoration as the square face,
  /// [extent] high, intrinsic width capped at [labelMaxWidth] (the label
  /// ellipsises past that).
  Widget _labelledFace(String text) {
    return Container(
      height: extent,
      constraints: const BoxConstraints(maxWidth: labelMaxWidth),
      padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
      decoration: const BoxDecoration(
        color: BrandColors.base,
        borderRadius: _buttonRadius,
        boxShadow: VelvetShadows.extrudedSmall,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          iconWidget ?? Icon(icon, color: BrandColors.textSecondary, size: 22),
          const SizedBox(width: VelvetSpacing.xs),
          Flexible(
            child: ExcludeSemantics(
              child: Text(
                text,
                style: VelvetText.bodyStrong(),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Phase 4.3 — Avatar edit affordance (NeumorphicAvatarEditor).
//
// Ported verbatim from
// `docs/signup-designs/MasterEditScreen/lib/widgets/neumorphic.dart`
// (`NeumorphicAvatarEditor`). Color references changed from `VelvetColors.*`
// to `BrandColors.*`; all VelvetSpacing/VelvetRadii/VelvetShadows are
// identical in production.
// ---------------------------------------------------------------------------

/// Display state for [NeumorphicAvatarEditor].
enum AvatarEditState {
  /// No photo yet — initials placeholder on a warm inset disc.
  pristine,

  /// A photo is set — rendered as a muted camel gradient stand-in (Phase 4.4
  /// replaces this with a real [Image.network] thumbnail).
  loaded,

  /// Picker / upload in flight — cream overlay + camel spinner over the disc.
  picking,
}

/// The avatar-edit affordance at the top of [MasterEditScreen].
///
/// An extruded neumorphic ring (104 dp) cradles a 96 dp avatar disc —
/// either an initials placeholder, a loaded photo gradient, or a picking
/// overlay — with a 30 dp camel camera badge anchored at the bottom-right.
///
/// frontend-design craft: depth is read entirely through the paired
/// light/dark neumorphic shadows; the 4 dp gap between the inner disc and
/// the outer ring gives the inset breathing room so it reads as a physical
/// pillow pressed up from the taupe surface.
class NeumorphicAvatarEditor extends StatefulWidget {
  const NeumorphicAvatarEditor({
    super.key,
    required this.state,
    required this.initials,
    required this.onTap,
    this.semanticLabel = 'Змінити фото профілю',
    this.imageUrl,
    this.previewFile,
    this.progress,
    this.uploadFailed = false,
    this.onRetry,
    this.badgeOnRing = false,
    this.onPhotoTap,
    this.photoSemanticLabel,
    this.ringDiameter,
  });

  /// Which display state to render.
  final AvatarEditState state;

  /// Initials shown in the [AvatarEditState.pristine] placeholder.
  final String initials;

  /// Action invoked when the user taps the camera badge.
  final VoidCallback onTap;

  /// Accessibility label for the outer [Semantics] wrapper.
  final String semanticLabel;

  /// Phase 072 — the uploaded photo, rendered in [AvatarEditState.loaded] /
  /// [AvatarEditState.picking] through the allow-listed `RemoteImage` (a
  /// disallowed / failing URL falls back to the camel gradient). Null keeps the
  /// gradient stand-in.
  final String? imageUrl;

  /// Phase 072 — the just-picked local file, shown instead of [imageUrl] while
  /// it uploads. Goes through `LocalPreviewImage` (a `File`, never a URL).
  final File? previewFile;

  /// Phase 072 — upload progress 0.0–1.0 for [AvatarEditState.picking]. Null
  /// keeps the indeterminate spinner. At >= 1.0 the ring turns indeterminate
  /// again (the server may still reject), so 100% never reads as "done".
  final double? progress;

  /// Phase 072 — the upload failed: cream veil + a 48 dp retry target
  /// ([onRetry]) over the disc. Ignored while [AvatarEditState.picking].
  final bool uploadFailed;

  /// Invoked by the retry target shown when [uploadFailed].
  final VoidCallback? onRetry;

  /// Phase 367 (layout fix) — seat the camera badge ON the ring's lower-right
  /// arc (its centre on the ring edge at 45°) and shrink the layout box to the
  /// [_ring] diameter, instead of overhanging the ring by 18 dp each axis.
  /// For the header-row avatars (`SelfAvatarEditor`), where an overhanging
  /// badge ran into the text column beside it. ADDITIVE: `false` (every other
  /// caller — the centred «Особисті дані» editors) keeps the 122 dp box and the
  /// overhanging badge, byte-identical to before.
  final bool badgeOnRing;

  /// ADDITIVE (2026-11-21): a tap on the ring / disc itself (not the badge).
  /// `null` (the default) → the disc stays inert, exactly as before.
  final VoidCallback? onPhotoTap;

  /// ADDITIVE: the spoken label of the [onPhotoTap] target (e.g.
  /// «Переглянути фото»). `null` → the target adds no semantics node.
  final String? photoSemanticLabel;

  /// ADDITIVE (phase 671) — a smaller ring for the salon setup hub «Фото» page
  /// (64 dp, design feedback #3). Non-null → the ring is this many dp, the
  /// disc [_ring] − [_disc] smaller than it, the badge and the monogram scale
  /// by the same ratio, and the layout box is the ring (the badge sits ON the
  /// ring, as with [badgeOnRing], which this implies). `null` (every existing
  /// caller) → the 104 dp ring, byte-identical to before.
  final double? ringDiameter;

  static const Key photoTapKey = Key('avatar-editor-photo');

  /// Outer extruded ring diameter.
  static const double _ring = 104;

  /// Inner avatar disc diameter.
  static const double _disc = 96;

  /// Public [_disc]: the logical size a photo is decoded at (e.g. to precache
  /// the remote image at exactly the size this editor will request).
  static const double discSize = _disc;

  /// Ring minus disc (8 dp): a smaller `ringDiameter` keeps this inset.
  static const double ringInset = _ring - _disc;

  /// Public [_ring]: the header-row footprint (`badgeOnRing: true`) — what a
  /// sibling state standing in for this editor (an error / placeholder slot)
  /// must size itself to so swapping the two never shifts the row.
  static const double ringSize = _ring;

  // Cached initials style — Comfortaa 30/700, accentDeep. Computed once at
  // class-load time so build() never calls GoogleFonts on every frame.
  static final TextStyle _initialsStyle = VelvetText.displayName().copyWith(
    fontSize: 30,
    color: BrandColors.accentDeep,
  );

  @override
  State<NeumorphicAvatarEditor> createState() => _NeumorphicAvatarEditorState();
}

class _NeumorphicAvatarEditorState extends State<NeumorphicAvatarEditor> {
  bool get _picking => widget.state == AvatarEditState.picking;

  /// Ring / disc / scale for this instance — the 104 / 96 dp default unless
  /// [NeumorphicAvatarEditor.ringDiameter] shrinks it.
  double get _ringD => widget.ringDiameter ?? NeumorphicAvatarEditor._ring;
  double get _discD => _ringD - NeumorphicAvatarEditor.ringInset;
  double get _scale => _ringD / NeumorphicAvatarEditor._ring;

  Widget _discContent() {
    switch (widget.state) {
      case AvatarEditState.pristine:
        return Center(
          child: Text(
            widget.initials,
            style: widget.ringDiameter == null
                ? NeumorphicAvatarEditor._initialsStyle
                : NeumorphicAvatarEditor._initialsStyle.copyWith(
                    fontSize: 30 * _scale,
                  ),
          ),
        );
      case AvatarEditState.loaded:
      case AvatarEditState.picking:
        // Muted camel gradient — the base layer and the fallback of both photo
        // sources below.
        const Widget gradient = DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                BrandColors.accentLogo,
                BrandColors.accent,
                BrandColors.accentLatte,
              ],
              stops: <double>[0.0, 0.55, 1.0],
            ),
          ),
        );
        final File? preview = widget.previewFile;
        final String? url = widget.imageUrl;
        Widget image = preview != null
            ? LocalPreviewImage(
                file: preview,
                width: _discD,
                height: _discD,
                fallback: gradient,
              )
            : url != null
            ? RemoteImage(
                url: url,
                width: _discD,
                height: _discD,
                shape: RemoteImageShape.circle,
                excludeFromSemantics: true,
                fallback: gradient,
              )
            : gradient;
        if (_picking) {
          image = Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Upload path only: the photo is cached as its own layer so the
              // spinner repaint never re-rasterises it.
              RepaintBoundary(child: image),
              UploadProgressOverlay(progress: widget.progress, circular: true),
            ],
          );
        } else if (widget.uploadFailed) {
          image = Stack(
            fit: StackFit.expand,
            children: <Widget>[
              RepaintBoundary(child: image),
              UploadFailedOverlay(onRetry: widget.onRetry, circular: true),
            ],
          );
        }
        return image;
    }
  }

  /// Wraps the ring in [NeumorphicAvatarEditor.onPhotoTap]'s target; no
  /// callback (the default) → [ring] untouched. A busy editor keeps the SAME
  /// wrapper with its tap / label off, so starting or finishing a pick never
  /// reparents (and fully rebuilds) the ring. Paints nothing.
  Widget _photoTap(Widget ring) {
    final VoidCallback? onPhotoTap = widget.onPhotoTap;
    if (onPhotoTap == null) return ring;
    final VoidCallback? onTap = _picking ? null : onPhotoTap;
    final Widget target = GestureDetector(
      key: NeumorphicAvatarEditor.photoTapKey,
      // Busy: hits fall through to the ring exactly as with no wrapper.
      behavior: _picking
          ? HitTestBehavior.deferToChild
          : HitTestBehavior.opaque,
      onTap: onTap,
      child: ring,
    );
    final String? label = widget.photoSemanticLabel;
    if (label == null) return target;
    return Semantics(
      button: !_picking,
      label: _picking ? null : label,
      onTap: onTap,
      excludeSemantics: !_picking,
      child: target,
    );
  }

  @override
  Widget build(BuildContext context) {
    final double? progress = widget.progress;
    return Semantics(
      button: true,
      enabled: !_picking,
      label: widget.semanticLabel,
      // Phase 072 — expose the upload percentage while picking (capped at 99 so
      // an unconfirmed upload never announces 100%).
      value: _picking && progress != null
          ? UploadProgressSpinner.percentLabel(progress)
          : null,
      child: SizedBox(
        // Room for the badge overflowing the ring bottom-right (+18 each axis)
        // — none when [badgeOnRing] seats it inside the ring's box.
        height: widget.badgeOnRing || widget.ringDiameter != null
            ? _ringD
            : NeumorphicAvatarEditor._ring + 18,
        width: widget.badgeOnRing || widget.ringDiameter != null
            ? _ringD
            : NeumorphicAvatarEditor._ring + 18,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            // Outer extruded ring — tappable only with [onPhotoTap].
            _photoTap(
              Container(
                height: _ringD,
                width: _ringD,
                decoration: const BoxDecoration(
                  color: BrandColors.base,
                  shape: BoxShape.circle,
                  boxShadow: VelvetShadows.extrudedCard,
                ),
                padding: const EdgeInsets.all(AppSpacing.xxs),
                child: ClipOval(
                  child: SizedBox(
                    height: _discD,
                    width: _discD,
                    child: _discContent(),
                  ),
                ),
              ),
            ),
            // Camera edit badge — bottom-right, offset from ring edge.
            // PROMOTED to [PhotoEditBadge] (Phase 369) so the salon logo
            // editor wears the same badge; renders exactly as before.
            Positioned(
              right: 0,
              bottom: 0,
              child: PhotoEditBadge(
                busy: _picking,
                onTap: widget.onTap,
                size: widget.ringDiameter == null
                    ? PhotoEditBadge.defaultSize
                    : PhotoEditBadge.defaultSize * _scale,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The camel camera badge of a photo editor — PROMOTED (Phase 369) out of
/// [NeumorphicAvatarEditor]'s private build so the salon logo editor wears
/// the SAME badge (REUSE-FIRST: one badge, one fix, every photo editor).
///
/// A [size] dp camel disc with a white camera glyph, raised by
/// [VelvetShadows.extrudedSmall]; it flattens while pressed and, while
/// [busy], shows an hourglass and ignores taps. [badgeKey] keys the disc
/// (finders / the badge-vs-text geometry guard); [size] defaults to the
/// avatar editor's 30 dp — every pre-369 call renders byte-identically.
class PhotoEditBadge extends StatefulWidget {
  const PhotoEditBadge({
    super.key,
    required this.onTap,
    this.busy = false,
    this.size = defaultSize,
    this.badgeKey = const Key('avatar-edit-badge'),
  });

  /// Invoked on tap (never while [busy]).
  final VoidCallback onTap;

  /// An upload / removal is in flight: hourglass glyph, flat, inert.
  final bool busy;

  /// Diameter of the disc.
  final double size;

  /// Key of the disc itself.
  final Key badgeKey;

  /// The avatar editor's badge diameter.
  static const double defaultSize = 30;

  /// Glyph size relative to [size] (18 dp on the 30 dp disc).
  static const double _glyphRatio = 0.6;

  @override
  State<PhotoEditBadge> createState() => _PhotoEditBadgeState();
}

class _PhotoEditBadgeState extends State<PhotoEditBadge> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool busy = widget.busy;
    return GestureDetector(
      onTapDown: busy ? null : (_) => setState(() => _pressed = true),
      onTapCancel: busy ? null : () => setState(() => _pressed = false),
      onTapUp: busy
          ? null
          : (_) {
              setState(() => _pressed = false);
              widget.onTap();
            },
      child: AnimatedContainer(
        key: widget.badgeKey,
        duration: const Duration(milliseconds: 140),
        height: widget.size,
        width: widget.size,
        decoration: BoxDecoration(
          color: BrandColors.accent,
          shape: BoxShape.circle,
          boxShadow: _pressed || busy ? null : VelvetShadows.extrudedSmall,
        ),
        child: Icon(
          busy ? Icons.hourglass_top_rounded : Icons.photo_camera_rounded,
          color: BrandColors.white,
          size: widget.size * PhotoEditBadge._glyphRatio,
        ),
      ),
    );
  }
}
