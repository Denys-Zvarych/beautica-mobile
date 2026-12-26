// Pins the schedule editor stub's back button to the shared VelvetTopBar
// geometry (48x48 at x = 24). Regression: it used to sit in AppBar.leading,
// stretched to 56x56 and flush with the screen edge.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_editor_stubs.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/pump_app.dart';

void main() {
  testWidgets('PerDateOverrideStubScreen back button is 48x48 at x = 24', (
    tester,
  ) async {
    final GoRouter router = GoRouter(
      initialLocation: '/stub',
      routes: <RouteBase>[
        GoRoute(
          path: '/stub',
          builder: (_, _) => const PerDateOverrideStubScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(router);
    await tester.pump();

    expect(find.byType(VelvetTopBar), findsOneWidget);
    final Finder back = find.byType(NeumorphicIconButton);
    expect(back, findsOneWidget);
    expect(tester.getTopLeft(back).dx, 24);
    expect(tester.getSize(back), const Size(48, 48));
  });
}
