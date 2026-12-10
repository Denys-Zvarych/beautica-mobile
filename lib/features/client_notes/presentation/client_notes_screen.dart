// M623 (CLI-114) — «Нотатки про клієнта»: every note the master wrote about
// one client, newest first; no sort, no service filter; an empty list has no
// call to action. Chrome is reused: ProfileScaffold, BookingsSkeleton,
// SalonNoticeCard. A card tap opens the note view (edit lives only there).

import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/my_bookings_states.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/features/client_notes/presentation/note_labels.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_note_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/salon_notice_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ClientNotesScreen extends ConsumerStatefulWidget {
  const ClientNotesScreen({super.key, required this.client});

  final ClientRef client;

  @override
  ConsumerState<ClientNotesScreen> createState() => _ClientNotesScreenState();
}

class _ClientNotesScreenState extends ConsumerState<ClientNotesScreen> {
  late final ScreenProtectionManager _screenProtection;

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

  @override
  Widget build(BuildContext context) {
    final ClientRef client = widget.client;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<List<ClientNote>> async = ref.watch(
      clientNotesProvider(client),
    );
    final List<ClientNote>? notes = async.value;
    final bool hasList = notes != null && notes.isNotEmpty;
    final Widget body = async.when(
      loading: () => BookingsSkeleton(
        key: const Key('client-notes-loading'),
        count: 3,
        semanticsLabel: l10n.clientNotesLoadingSemantics,
        rowBuilder: (BuildContext _, int _) => const ClientNoteCardSkeleton(),
      ),
      error: (Object e, StackTrace _) => ErrorState(
        key: const Key('client-notes-error'),
        failure: asScreenFailure(e),
        onRetry: () => ref.invalidate(clientNotesProvider(client)),
      ),
      data: (List<ClientNote> items) => items.isEmpty
          ? SalonNoticeCard(
              key: const Key('client-notes-empty'),
              icon: Icons.sticky_note_2_outlined,
              title: l10n.clientNotesEmptyTitle,
              body: l10n.clientNotesEmptyBody,
            )
          : const SizedBox.shrink(),
    );
    return ProfileScaffold(
      title: l10n.clientNotesTitle,
      bodyPadding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.sm,
        VelvetSpacing.lg,
        VelvetSpacing.xxl,
      ),
      // A long history is built lazily: only the visible cards exist.
      slivers: hasList
          ? <Widget>[
              SliverList.separated(
                key: const Key('client-notes-list'),
                itemCount: notes.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(height: VelvetSpacing.sm + 4),
                itemBuilder: (BuildContext context, int i) =>
                    NotePhotoRefreshScope(
                      key: ValueKey<String>(notes[i].id),
                      note: notes[i],
                      onRefresh: () =>
                          ref.invalidate(clientNotesProvider(client)),
                      child: ClientNoteCard(
                        note: notes[i],
                        onOpen: () => openNoteView(context, notes[i].bookingId),
                        onOpenPhoto: (int index) =>
                            openNotePhotos(context, notes[i], index),
                      ),
                    ),
              ),
            ]
          : null,
      child: body,
    );
  }
}
