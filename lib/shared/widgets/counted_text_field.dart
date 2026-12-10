// M623 (D2) — the inset multi-line field + live «N / max» counter, promoted
// from `leave_client_feedback_screen.dart`'s private `_CommentCard` field and
// `_CommentFooterRow` so the client-note editor reuses them (REUSE-FIRST).
// The feedback screen renders exactly as before; the new params are additive.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A `NeumorphicInset` > `TextField` (hard-capped at [maxLength]) with the
/// live counter under it: muted empty, `textSecondary` typing, error at the
/// cap. [hint] is optional (the note editor shows none, W075 D6).
class CountedTextField extends StatelessWidget {
  const CountedTextField({
    super.key,
    required this.controller,
    required this.maxLength,
    this.minLines = 4,
    this.maxLines = 5,
    this.hint,
    this.fieldKey,
    this.textCapitalization = TextCapitalization.none,
    this.enableIMEPersonalizedLearning = true,
  });

  final TextEditingController controller;
  final int maxLength;
  final int minLines;
  final int maxLines;
  final String? hint;

  /// Key of the inner `TextField` (tests type into it).
  final Key? fieldKey;
  final TextCapitalization textCapitalization;

  /// `false` keeps the text out of the keyboard's personalised-learning corpus
  /// (private client notes). Default `true` = unchanged for every caller.
  final bool enableIMEPersonalizedLearning;

  static final TextStyle _fieldStyle = VelvetText.bodyStrong14.copyWith(
    height: 1.45,
  );
  static final TextStyle _hintStyle = VelvetText.bookCommentHint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        NeumorphicInset(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: VelvetSpacing.md,
              vertical: VelvetSpacing.sm,
            ),
            child: TextField(
              key: fieldKey,
              controller: controller,
              maxLines: maxLines,
              minLines: minLines,
              maxLength: maxLength,
              inputFormatters: <TextInputFormatter>[
                LengthLimitingTextInputFormatter(maxLength),
              ],
              textCapitalization: textCapitalization,
              enableIMEPersonalizedLearning: enableIMEPersonalizedLearning,
              cursorColor: BrandColors.accentDeep,
              style: _fieldStyle,
              buildCounter:
                  (
                    BuildContext context, {
                    required int currentLength,
                    required int? maxLength,
                    required bool isFocused,
                  }) => null,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: hint == null ? null : _hintStyle,
              ),
            ),
          ),
        ),
        const SizedBox(height: VelvetSpacing.xs),
        CountedTextFieldFooter(controller: controller, maxLength: maxLength),
      ],
    );
  }
}

/// The live `$length / $maxLength` counter, right-aligned. Scoped to a
/// [ValueListenableBuilder] on the shared controller so a keystroke rebuilds
/// only this leaf row.
class CountedTextFieldFooter extends StatelessWidget {
  const CountedTextFieldFooter({
    super.key,
    required this.controller,
    required this.maxLength,
  });

  final TextEditingController controller;
  final int maxLength;

  static final TextStyle _fullStyle = VelvetText.feedbackCounter.copyWith(
    color: BrandColors.error,
  );
  static final TextStyle _activeStyle = VelvetText.feedbackCounter.copyWith(
    color: BrandColors.textSecondary,
  );
  static final TextStyle _emptyStyle = VelvetText.feedbackCounter.copyWith(
    color: BrandColors.muted,
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (BuildContext context, TextEditingValue value, _) {
        final int length = value.text.characters.length;
        final TextStyle counterStyle = length >= maxLength
            ? _fullStyle
            : (length > 0 ? _activeStyle : _emptyStyle);
        return Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text('$length / $maxLength', style: counterStyle),
        );
      },
    );
  }
}
