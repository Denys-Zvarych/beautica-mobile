// M623 (D2) — the trash action at the right of a screen's top bar, promoted
// from `service_edit_screen.dart`'s inline `IconButton` so the note editor
// reuses the same widget (REUSE-FIRST): outlined delete icon in the error
// colour, tooltip = the action's name.

import 'package:flutter/material.dart';

/// Top-bar delete icon. [key] lands on the [IconButton] itself — the exact
/// widget callers (and their tests) found by `btn-delete-service` before the
/// promotion.
Widget appBarDeleteAction(
  BuildContext context, {
  Key? key,
  required String tooltip,
  required VoidCallback? onPressed,
}) {
  return IconButton(
    key: key,
    icon: const Icon(Icons.delete_outline),
    color: Theme.of(context).colorScheme.error,
    tooltip: tooltip,
    onPressed: onPressed,
  );
}
