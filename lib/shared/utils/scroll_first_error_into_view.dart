import 'package:flutter/material.dart';

/// No scroll animation when the system asks for animations to be off.
Duration _scrollDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 250);

/// After a failed `Form.validate()`: scrolls the first [FormField] under
/// [formContext] that reports an error towards the TOP of the viewport.
///
/// Why: with the keyboard up, the failure snackbar (`showErrorSnack`) sits
/// over the lower part of the page and hid the inline field error. Aligning
/// the invalid field near the top keeps its inline error clear of both the
/// keyboard and the snackbar.
///
/// Runs after the current frame (the error text has to be laid out first);
/// a no-op when nothing is invalid or the context is gone.
void scrollFirstFormErrorIntoView(BuildContext? formContext) {
  if (formContext == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!formContext.mounted) return;
    BuildContext? target;
    void visit(Element element) {
      if (target != null) return;
      if (element is StatefulElement) {
        final State<StatefulWidget> state = element.state;
        if (state is FormFieldState<dynamic> && state.hasError) {
          target = element;
          return;
        }
      }
      element.visitChildren(visit);
    }

    (formContext as Element).visitChildren(visit);
    final BuildContext? found = target;
    if (found == null || !found.mounted) return;
    Scrollable.ensureVisible(
      found,
      alignment: 0.1,
      duration: _scrollDuration(found),
      curve: Curves.easeOut,
    );
  });
}

/// Scrolls the widget holding [key] wholly into view, with [margin] around it
/// (room for its shadow), once the current frame has laid it out — for a
/// submit error box at the end of a long page, above a pinned button. Moves
/// nothing when it is already visible; a no-op when it is gone.
void scrollIntoViewAfterFrame(GlobalKey key, {double margin = 0}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final BuildContext? context = key.currentContext;
    final RenderObject? box = context?.findRenderObject();
    if (context == null || box is! RenderBox || !box.attached) return;
    box.showOnScreen(
      rect: (Offset.zero & box.size).inflate(margin),
      duration: _scrollDuration(context),
      curve: Curves.easeOut,
    );
  });
}
