// Impeller-GLES corner-square regression for [MasterAvatarBadge].
//
// The structural guard (`impeller_circle_shadow_guard_test.dart`) scans source;
// this pins the RENDERED decoration: an RRect badge lifted by
// `VelvetShadows.borderedButton` (non-offset, attenuated) — never an opaque
// offset shadow, which paints a white corner square on Impeller-GLES.

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_avatar_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

List<BoxDecoration> _decorations(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(MasterAvatarBadge),
        matching: find.byType(DecoratedBox),
      ),
    )
    .map((DecoratedBox d) => d.decoration)
    .whereType<BoxDecoration>()
    .toList();

void main() {
  for (final MapEntry<String, MasterAvatarBadge> c
      in <String, MasterAvatarBadge>{
        'without photo: RRect + borderedButton shadow, no opaque offset shadow':
            const MasterAvatarBadge(),
        // example.invalid never resolves: only the outer frame is asserted, the
        // image load is not required.
        'with photo url: outer frame uses borderedButton (image load not '
            'required)': const MasterAvatarBadge(
          imageUrl: 'https://example.invalid/m.jpg',
        ),
      }.entries) {
    testWidgets(c.key, (tester) async {
      await tester.pumpApp(Center(child: c.value));

      // The photo branch must really render (not silently fall into the glyph
      // path), and the glyph branch must not.
      expect(
        find.byType(RemoteImage),
        c.key.startsWith('with photo') ? findsOneWidget : findsNothing,
      );

      final List<BoxDecoration> all = _decorations(tester);
      expect(all, isNotEmpty);
      final BoxDecoration badge = all.first;
      expect(badge.shape, isNot(BoxShape.circle));
      expect(badge.borderRadius, BorderRadius.circular(24));
      expect(badge.boxShadow, VelvetShadows.borderedButton);
      for (final BoxDecoration d in all) {
        for (final BoxShadow s in d.boxShadow ?? const <BoxShadow>[]) {
          expect(
            s.offset != Offset.zero && (s.color.a * 255).round() == 0xFF,
            isFalse,
            reason:
                'opaque + offset shadow $s reintroduces the Impeller square',
          );
        }
      }
    });
  }
}
