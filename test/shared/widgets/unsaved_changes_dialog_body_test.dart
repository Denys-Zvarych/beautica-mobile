// M623 — `UnsavedChangesDialog` gained an optional `body`; with none it renders
// the service form's default text (every existing caller unchanged).
import 'package:beautica_mobile/features/services/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('no body → the default service-form text', (tester) async {
    await tester.pumpApp(const UnsavedChangesDialog());
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(UnsavedChangesDialog)),
    );
    expect(find.text(l10n.serviceUnsavedChangesBody), findsOneWidget);
  });

  testWidgets('a given body replaces it', (tester) async {
    await tester.pumpApp(
      const UnsavedChangesDialog(body: 'Нотатка не збережена'),
    );
    expect(
      find.byWidgetPredicate(
        (Widget w) => w is Text && w.data == 'Нотатка не збережена',
      ),
      findsOneWidget,
    );
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(UnsavedChangesDialog)),
    );
    expect(find.text(l10n.serviceUnsavedChangesBody), findsNothing);
  });
}
