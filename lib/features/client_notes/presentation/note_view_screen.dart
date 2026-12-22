// M623 (CLI-115) — «Нотатка до візиту»: the note view. Every card tap lands
// here; EDIT exists ONLY here («Змінити нотатку», the author only). The card
// is `NoteDetailCard` (read mode) — the editor renders the SAME widget with
// `editable: true`. The view fetches the block of the booking and renders
// `.note` (D8).

import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/my_bookings_states.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_display_provider.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_photo_queue.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/features/client_notes/presentation/note_labels.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_detail_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/salon_notice_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NoteViewScreen extends ConsumerStatefulWidget {
  const NoteViewScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<NoteViewScreen> createState() => _NoteViewScreenState();
}

class _NoteViewScreenState extends ConsumerState<NoteViewScreen> {
  late final ScreenProtectionManager _screenProtection;

  String get bookingId => widget.bookingId;

  @override
  void initState() {
    super.initState();
    // Private client data: blur the app-switcher snapshot (as the editor does).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
  }

  @override
  void dispose() {
    _screenProtection.release();
    super.dispose();
  }

  /// «Змінити нотатку» → the editor in edit mode; a delete there closes this
  /// view too.
  Future<void> _edit(BuildContext context) async {
    final NoteEditorResult? r = await openNoteEditorWithFeedback(
      context,
      bookingId,
    );
    if (!context.mounted) return;
    if (r == NoteEditorResult.deleted) {
      context.popOrGo(
        noteBookingDetailRoute(
          authUserRoleOrNull(ref.read(authProvider)),
          bookingId,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<ClientNoteBlock> async = ref.watch(
      clientNoteBlockProvider(bookingId),
    );
    final Widget body = async.when(
      loading: () => BookingsSkeleton(
        key: const Key('client-note-view-loading'),
        count: 1,
        semanticsLabel: l10n.clientNotesLoadingSemantics,
      ),
      error: (Object e, StackTrace _) => ErrorState(
        key: const Key('client-note-view-error'),
        failure: asScreenFailure(e),
        onRetry: () => ref.invalidate(clientNoteBlockProvider(bookingId)),
      ),
      data: (ClientNoteBlock block) {
        final ClientNote? note = block.note;
        if (note == null) {
          return SalonNoticeCard(
            key: const Key('client-note-view-missing'),
            icon: Icons.sticky_note_2_outlined,
            title: l10n.clientNotesEmptyTitle,
            body: l10n.clientNotesEmptyBody,
          );
        }
        // M626 — photos a background job removes are hidden at once; the
        // author's pending / failed adds are the portfolio's tiles.
        final ClientNoteDisplay display = ref.watch(
          clientNoteDisplayProvider(bookingId),
        );
        final List<ClientNotePhoto> stored = display.visible(note.photos);
        return NotePhotoRefreshScope(
          note: note,
          onRefresh: () => ref.invalidate(clientNoteBlockProvider(bookingId)),
          child: Column(
            key: const Key('client-note-view'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              NoteDetailCard(
                serviceName: note.serviceName,
                categoryKey: note.categoryKey,
                visitLabel: noteVisitLabel(note.startsAt),
                text: note.text,
                // M625 (D3) — salon roles see who wrote the note.
                author:
                    showsNoteAuthorRow(
                      ref.watch(authProvider.select(authUserRoleOrNull)),
                    )
                    ? note.author
                    : null,
                photos: <NoteEditorPhoto>[
                  for (final ClientNotePhoto p in stored) StoredNotePhoto(p),
                ],
                jobAdds: note.editable
                    ? display.adds
                    : const <PendingNotePhoto>[],
                onRetryJobAdd: (String id) => ref
                    .read(clientNotePhotoQueueProvider.notifier)
                    .retry(bookingId, id),
                onDiscardJobAdd: (String id) => ref
                    .read(clientNotePhotoQueueProvider.notifier)
                    .discard(bookingId, id),
                onOpenPhoto: (int i) =>
                    openNotePhotos(context, note.copyWith(photos: stored), i),
              ),
              if (note.editable) ...<Widget>[
                const SizedBox(height: VelvetSpacing.lg),
                NeumorphicButton(
                  key: const Key('client-note-edit'),
                  label: l10n.clientNoteEditCta,
                  icon: Icons.edit_rounded,
                  onPressed: () => _edit(context),
                ),
              ],
            ],
          ),
        );
      },
    );
    // The button and system back share one value (DC11).
    final String fallback = noteBookingDetailRoute(
      ref.watch(authProvider.select(authUserRoleOrNull)),
      bookingId,
    );
    return PopOrGoScope(
      fallback: fallback,
      child: ProfileScaffold(
        backKey: const Key('note-view-back'),
        onBack: () => context.popOrGo(fallback),
        title: l10n.clientNoteLabelThisVisit,
        bodyPadding: const EdgeInsets.fromLTRB(
          VelvetSpacing.lg,
          VelvetSpacing.sm,
          VelvetSpacing.lg,
          VelvetSpacing.xxl,
        ),
        child: body,
      ),
    );
  }
}
