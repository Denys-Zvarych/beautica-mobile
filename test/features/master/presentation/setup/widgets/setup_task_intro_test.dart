// DC-E (device check 2026-12-16) — `SetupTaskIntro` stretches its column, so
// the headline's left edge sits at the padding inset even when every line is
// short and the intro is centred by its parent (a `start`-aligned Column
// shrink-wraps to its widest child and the parent then centres THAT).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/master/presentation/setup/widgets/setup_task_intro.dart';

void main() {
  testWidgets('a short lead inside a centred Column keeps the headline at the '
      'padding inset', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SetupTaskIntro(title: 'Headline', lead: 'Short'),
            ],
          ),
        ),
      ),
    );

    final Finder intro = find.byKey(const Key('setup-task-intro'));
    final Finder title = find.text('Headline');
    expect(intro, findsOneWidget);
    expect(
      tester.getTopLeft(title).dx,
      VelvetSpacing.lg,
      reason: 'headline left edge = the lg padding inset, not centred',
    );
    expect(
      tester.getSize(intro).width,
      tester.getSize(find.byType(Scaffold)).width - 2 * VelvetSpacing.lg,
      reason: 'the column fills the width between the paddings',
    );
  });

  // DC-T (device check 2026-12-16): the headline was too big (21).
  testWidgets('the headline renders at 15 or smaller', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SetupTaskIntro(title: 'Headline', lead: 'Short'),
        ),
      ),
    );

    final RenderParagraph title = tester.renderObject<RenderParagraph>(
      find.text('Headline'),
    );
    expect(title.text.style!.fontSize!, lessThanOrEqualTo(15));
  });
}
