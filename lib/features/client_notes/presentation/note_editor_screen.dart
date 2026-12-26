// M623 (CLI-116) — the note EDITOR («Нова нотатка» / «Редагувати нотатку»).
// Opened by «+ Додати нотатку» (add) and «Змінити нотатку» on the view (edit;
// add vs edit comes from the block payload). It IS the note view's card with
// `editable: true`; «Зберегти» is a `NeumorphicButton`, disabled until text OR
// a photo exists; edit mode only: a top-right app-bar delete action → a
// `ConfirmDialogShell`; leaving with changes → `UnsavedChangesDialog` with the
// note body. «Зберегти» sends the non-blank text, hands the photos to the
// background queue (M626) and pops with a `NoteEditorResult`; system back is
// held while the text call runs. A booking's pending / failed background photos
// show as the portfolio's tiles with retry + remove.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart'
    show PickManyResult;
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/navigation/overlay_navigation.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booking_detail_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/my_bookings_states.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_display_provider.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart'
    show showsNoteAuthorRow;
import 'package:beautica_mobile/features/client_notes/application/note_editor_controller.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/features/client_notes/presentation/note_labels.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_detail_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_privacy_hint.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/features/services/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/app_bar_delete_action.dart';
import 'package:beautica_mobile/shared/widgets/confirm_dialog_shell.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class NoteEditorScreen extends ConsumerWidget {
  const NoteEditorScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<NoteEditorState> async = ref.watch(
      noteEditorControllerProvider(bookingId),
    );
    return async.when(
      loading: () => _shell(
        context,
        l10n.clientNoteEditorNewTitle,
        BookingsSkeleton(
          key: const Key('client-note-editor-loading'),
          count: 1,
          semanticsLabel: l10n.clientNotesLoadingSemantics,
        ),
      ),
      error: (Object e, StackTrace _) => _shell(
        context,
        l10n.clientNoteEditorNewTitle,
        ErrorState(
          key: const Key('client-note-editor-error'),
          failure: asScreenFailure(e),
          onRetry: () =>
              ref.invalidate(noteEditorControllerProvider(bookingId)),
        ),
      ),
      data: (NoteEditorState s) =>
          _EditorLoaded(bookingId: bookingId, initial: s),
    );
  }

  Widget _shell(BuildContext context, String title, Widget child) =>
      PopOrGoScope(
        fallback: _editorBackFallback(bookingId),
        child: ProfileScaffold(
          title: title,
          backKey: _kEditorBackKey,
          onBack: () => context.popOrGo(_editorBackFallback(bookingId)),
          bodyPadding: const EdgeInsets.fromLTRB(
            VelvetSpacing.lg,
            VelvetSpacing.sm,
            VelvetSpacing.lg,
            VelvetSpacing.xxl,
          ),
          child: child,
        ),
      );
}

const Key _kEditorBackKey = Key('note-editor-back');

/// M684 — the editor's lone-page back target (every state of it).
String _editorBackFallback(String bookingId) =>
    RouteNames.masterBookingNote(bookingId);

/// Resolves the visit the note belongs to (the note's own when it exists, else
/// the booking's) and hosts the form.
class _EditorLoaded extends ConsumerWidget {
  const _EditorLoaded({required this.bookingId, required this.initial});

  final String bookingId;
  final NoteEditorState initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ClientNote? note = initial.baseline;
    if (note != null) {
      return _EditorForm(
        bookingId: bookingId,
        initial: initial,
        serviceName: note.serviceName,
        categoryKey: note.categoryKey,
        startsAt: note.startsAt,
      );
    }
    final AsyncValue<Booking> booking = ref.watch(
      bookingDetailProvider(bookingId),
    );
    final AppLocalizations l10n = AppLocalizations.of(context);
    return booking.when(
      loading: () => PopOrGoScope(
        fallback: _editorBackFallback(bookingId),
        child: ProfileScaffold(
          backKey: _kEditorBackKey,
          onBack: () => context.popOrGo(_editorBackFallback(bookingId)),
          title: l10n.clientNoteEditorNewTitle,
          child: BookingsSkeleton(
            key: const Key('client-note-editor-loading'),
            count: 1,
            semanticsLabel: l10n.clientNotesLoadingSemantics,
          ),
        ),
      ),
      error: (Object e, StackTrace _) => PopOrGoScope(
        fallback: _editorBackFallback(bookingId),
        child: ProfileScaffold(
          backKey: _kEditorBackKey,
          onBack: () => context.popOrGo(_editorBackFallback(bookingId)),
          title: l10n.clientNoteEditorNewTitle,
          child: ErrorState(
            key: const Key('client-note-editor-error'),
            failure: asScreenFailure(e),
            onRetry: () => ref.invalidate(bookingDetailProvider(bookingId)),
          ),
        ),
      ),
      data: (Booking b) => _EditorForm(
        bookingId: bookingId,
        initial: initial,
        serviceName: b.serviceName,
        categoryKey: b.categoryKey,
        startsAt: b.startAt,
      ),
    );
  }
}

class _EditorForm extends ConsumerStatefulWidget {
  const _EditorForm({
    required this.bookingId,
    required this.initial,
    required this.serviceName,
    required this.categoryKey,
    required this.startsAt,
  });

  final String bookingId;
  final NoteEditorState initial;
  final String serviceName;
  final String? categoryKey;
  final DateTime startsAt;

  @override
  ConsumerState<_EditorForm> createState() => _EditorFormState();
}

class _EditorFormState extends ConsumerState<_EditorForm> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial.text,
  );
  late final ScreenProtectionManager _screenProtection;
  bool _picking = false;

  NoteEditorController get _ctrl =>
      ref.read(noteEditorControllerProvider(widget.bookingId).notifier);

  @override
  void initState() {
    super.initState();
    // The note is private client data: blur the app-switcher snapshot.
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
    _text.addListener(() => _ctrl.setText(_text.text));
  }

  @override
  void dispose() {
    _screenProtection.release();
    _text.dispose();
    super.dispose();
  }

  NoteEditorState get _state =>
      ref.read(noteEditorControllerProvider(widget.bookingId)).value ??
      widget.initial;

  /// What the opener gets when the editor closes without a delete: `saved`
  /// when at least one call succeeded (D7 «Leaving the editor»).
  NoteEditorResult? get _leaveResult =>
      _state.savedSomething ? NoteEditorResult.saved : null;

  /// M684 — carries a result, so it cannot use `popOrGo`. A lone editor goes
  /// to the note, or to the booking once the note is deleted (DC11).
  void _close(NoteEditorResult? result) {
    if (context.canPop()) {
      context.pop(result);
      return;
    }
    context.go(
      result == NoteEditorResult.deleted
          ? noteBookingDetailRoute(
              authUserRoleOrNull(ref.read(authProvider)),
              widget.bookingId,
            )
          : _editorBackFallback(widget.bookingId),
    );
  }

  Future<void> _leave() async {
    final NoteEditorState s = _state;
    if (s.saving) return; // system back is held while the queue runs
    if (!s.dirty) {
      _close(_leaveResult);
      return;
    }
    final bool? discard = await showDialogOnce<bool>(
      context: context,
      builder: (BuildContext _) => UnsavedChangesDialog(
        body: AppLocalizations.of(context).clientNoteUnsavedBody,
      ),
    );
    if (discard == true && mounted) _close(_leaveResult);
  }

  Future<void> _confirmDelete() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool? ok = await showDialogOnce<bool>(
      context: context,
      builder: (BuildContext dialogContext) => ConfirmDialogShell(
        dialogKey: const Key('delete-client-note-dialog'),
        badge: const ConfirmDialogBadge(
          icon: Icons.delete_outline_rounded,
          tint: BrandColors.error,
          alpha: 0.16,
        ),
        title: l10n.clientNoteDeleteTitle,
        message: l10n.clientNoteDeleteBody,
        action: DestructiveButton(
          key: const Key('delete-client-note-confirm'),
          label: l10n.clientNoteDeleteConfirm,
          icon: Icons.delete_outline_rounded,
          onPressed: () => dismissOverlay(dialogContext, true),
        ),
        dismissKey: const Key('delete-client-note-cancel'),
        dismissLabel: l10n.clientNoteDeleteDismiss,
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _ctrl.delete();
    } on ClientNoteFailure {
      if (mounted) showErrorSnack(context, l10n.clientNoteSaveError);
      return;
    }
    if (mounted) _close(NoteEditorResult.deleted);
  }

  Future<void> _save() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final NoteSaveOutcome outcome = await _ctrl.save();
    if (!mounted) return;
    switch (outcome) {
      case NoteSaveOutcome.saved:
        _close(NoteEditorResult.saved);
      case NoteSaveOutcome.partial:
      case NoteSaveOutcome.stopped:
        showErrorSnack(context, l10n.clientNoteSaveError);
      case NoteSaveOutcome.conflict:
        // The controller reloaded the note: show it in the field too.
        _text.text = _state.text;
        showErrorSnack(context, l10n.clientNoteConflict);
      case NoteSaveOutcome.notWritable:
        showErrorSnack(context, l10n.clientNoteNotWritable);
    }
  }

  Future<void> _addPhoto() async {
    if (_picking) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() => _picking = true);
    try {
      final PickManyResult r = await _ctrl.pickPhotos();
      if (mounted && r.skipped > 0) {
        showErrorSnack(context, l10n.uploadErrorGeneric);
      }
    } on UploadFailure catch (f) {
      if (mounted) showErrorSnack(context, f.message(l10n));
    } on Failure catch (f) {
      if (mounted) showErrorSnack(context, f.userMessage(context));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final NoteEditorState s =
        ref.watch(noteEditorControllerProvider(widget.bookingId)).value ??
        widget.initial;
    final ClientNote? note = s.baseline;
    // M626 — the booking's background-upload photos, as the portfolio's tiles.
    final ClientNoteDisplay display = ref.watch(
      clientNoteDisplayProvider(widget.bookingId),
    );
    final ClientNotePhotoQueue queue = ref.read(
      clientNotePhotoQueueProvider.notifier,
    );
    return PopScope(
      canPop:
          !s.dirty &&
          !s.saving &&
          (GoRouter.maybeOf(context)?.canPop() ?? true),
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _leave();
      },
      child: ProfileScaffold(
        title: s.editing
            ? l10n.clientNoteEditorEditTitle
            : l10n.clientNoteEditorNewTitle,
        backKey: _kEditorBackKey,
        onBack: _leave,
        // Edit only: the app-bar delete action (service_edit_screen's, promoted).
        trailing: s.editing
            ? appBarDeleteAction(
                context,
                key: const Key('btn-delete-client-note'),
                tooltip: l10n.clientNoteDeleteTooltip,
                onPressed: s.saving ? null : _confirmDelete,
              )
            : null,
        bodyPadding: const EdgeInsets.fromLTRB(
          VelvetSpacing.lg,
          VelvetSpacing.sm,
          VelvetSpacing.lg,
          VelvetSpacing.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            NoteDetailCard(
              serviceName: widget.serviceName,
              categoryKey: widget.categoryKey,
              visitLabel: noteVisitLabel(widget.startsAt),
              photos: s.photos,
              jobAdds: display.adds,
              onRetryJobAdd: (String id) => queue.retry(widget.bookingId, id),
              onDiscardJobAdd: (String id) =>
                  queue.discard(widget.bookingId, id),
              // M625 (D3) — salon roles see who wrote the note.
              author:
                  showsNoteAuthorRow(
                    ref.watch(authProvider.select(authUserRoleOrNull)),
                  )
                  ? note?.author
                  : null,
              editable: true,
              fieldFooter: const NotePrivacyHint(),
              controller: _text,
              addPhotoBusy: _picking,
              onAddPhoto: s.saving ? null : _addPhoto,
              onRemovePhoto: _ctrl.removePhoto,
              onOpenPhoto: note == null
                  ? null
                  : (int i) {
                      final NoteEditorPhoto p = s.photos[i];
                      if (p is StoredNotePhoto) {
                        openNotePhotos(
                          context,
                          note.copyWith(
                            photos: <ClientNotePhoto>[
                              for (final NoteEditorPhoto q in s.photos)
                                if (q is StoredNotePhoto) q.photo,
                            ],
                          ),
                          s.photos.take(i).whereType<StoredNotePhoto>().length,
                        );
                      }
                    },
            ),
            const SizedBox(height: VelvetSpacing.lg),
            NeumorphicButton(
              key: const Key('client-note-save'),
              label: l10n.clientNoteSaveCta,
              loading: s.saving,
              onPressed: s.canSave || (!s.saving && display.adds.isNotEmpty)
                  ? _save
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
