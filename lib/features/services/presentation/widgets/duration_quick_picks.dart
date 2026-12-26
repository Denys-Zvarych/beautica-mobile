// Phase 662 — tap-to-fill duration chips for the add-services setup rows.
//
// Ported from docs/signup-designs/MasterOnboarding/lib/screens/
// services_step_screen.dart (`_DurationPick`). A tap types the minutes into
// the row's duration field exactly like the keyboard would; nothing is
// pre-selected (phase 472: the field starts empty) and there is no toggle-off.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Minutes offered by [DurationQuickPicks] (SVC-66).
const List<int> kDurationQuickPickMinutes = <int>[30, 45, 60, 90, 120];

/// A wrapping row of duration chips bound to [controller].
class DurationQuickPicks extends StatefulWidget {
  const DurationQuickPicks({
    super.key,
    required this.controller,
    this.onChanged,
    this.minutes = kDurationQuickPickMinutes,
  });

  final TextEditingController controller;

  /// Called with the new text after a chip wrote it into [controller].
  /// Optional: owners that listen to [controller] need no callback.
  final ValueChanged<String>? onChanged;

  final List<int> minutes;

  @override
  State<DurationQuickPicks> createState() => _DurationQuickPicksState();
}

class _DurationQuickPicksState extends State<DurationQuickPicks> {
  /// The controller's minutes when it is one of [DurationQuickPicks.minutes],
  /// else null: only a change of THIS value rebuilds the chips.
  int? _value;

  int? _selectedOf(String text) {
    final int? v = int.tryParse(text.trim());
    return v != null && widget.minutes.contains(v) ? v : null;
  }

  @override
  void initState() {
    super.initState();
    assert(
      widget.minutes.every((int m) => m >= 1 && m <= 480),
      'quick-pick minutes must be within the backend 1..480 bounds',
    );
    _value = _selectedOf(widget.controller.text);
    widget.controller.addListener(_sync);
  }

  @override
  void didUpdateWidget(DurationQuickPicks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    final int? next = _selectedOf(widget.controller.text);
    if (next == _value) return;
    setState(() => _value = next);
  }

  void _pick(int m) {
    final String text = '$m';
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onChanged?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Each chip is a full 48 dp hit box around a 32 dp pill; boxes never
    // overlap, so wrapped lines sit 16 dp apart (accepted, architect D6).
    return RepaintBoundary(
      child: Wrap(
        spacing: VelvetSpacing.xs + 2,
        runSpacing: 0,
        children: <Widget>[
          for (final int m in widget.minutes)
            _DurationQuickPickChip(
              key: Key('duration_quick_pick_$m'),
              label: _label(l10n, m),
              semanticLabel: l10n.durationQuickPickSemantics(_label(l10n, m)),
              selected: _value == m,
              onTap: () => _pick(m),
            ),
        ],
      ),
    );
  }

  static const double _pillHeight = 32;
  static const double _hitHeight = 48;

  static String _label(AppLocalizations l10n, int m) => switch (m) {
    30 => l10n.durationQuickPick30,
    45 => l10n.durationQuickPick45,
    60 => l10n.durationQuickPick60,
    90 => l10n.durationQuickPick90,
    120 => l10n.durationQuickPick120,
    _ => '$m',
  };
}

class _DurationQuickPickChip extends StatelessWidget {
  const _DurationQuickPickChip({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;

  static final Color _selectedFill = BrandColors.accent.withValues(alpha: 0.32);
  static final Color _selectedBorder = BrandColors.accent.withValues(
    alpha: 0.85,
  );
  static final Color _restBorder = BrandColors.faint.withValues(alpha: 0.6);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // 48 dp hit target around the 32 dp pill.
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: _DurationQuickPicksState._hitHeight,
          ),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              constraints: const BoxConstraints(
                minHeight: _DurationQuickPicksState._pillHeight,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                // Phase 666 (D8): a flat hairline pill at rest — no fill, no
                // shadow (the extruded shadow showed as a halo artefact).
                color: selected ? _selectedFill : Colors.transparent,
                borderRadius: BorderRadius.circular(VelvetRadii.pill),
                border: Border.all(
                  color: selected ? _selectedBorder : _restBorder,
                ),
              ),
              child: Text(
                label,
                style: VelvetText.bodyStrong().copyWith(
                  color: selected ? BrandColors.accentDeep : BrandColors.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
