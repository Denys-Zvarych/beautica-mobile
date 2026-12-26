// M623 (CLI-114) — «Нотатки про клієнта»: every note the master wrote about
// one client, newest first; no sort, no service filter; an empty list has no
// call to action. Chrome is reused: ProfileScaffold, BookingsSkeleton,
// SalonNoticeCard. A card tap opens the note view (edit lives only there).
// M625 (D3–D5): on the salon-wide page (response `viewerRole` OWNER / ADMIN)
// every card carries its author row and, with 2+ authors, the client card's
// `MasterChips` («Усі» + one chip per author, former masters included) filter
// the list on the device.

import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/my_bookings_states.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/features/client_notes/presentation/note_labels.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_note_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/features/clients/domain/client_card.dart'
    show ClientServedMaster;
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/clients/presentation/widgets/master_chips.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/salon_notice_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ClientNotesScreen extends ConsumerStatefulWidget {
  const ClientNotesScreen({
    super.key,
    required this.client,
    this.salonId,
    this.backFallbackRoute,
  });

  /// M684 — where back goes when this page is the only one; `null` keeps the
  /// plain pop.
  final String? backFallbackRoute;

  final ClientRef client;

  /// Owner / admin: the salon whose salon-wide page this is (M625 D1).
  /// `null` = the master's own list.
  final String? salonId;

  @override
  ConsumerState<ClientNotesScreen> createState() => _ClientNotesScreenState();
}

class _ClientNotesScreenState extends ConsumerState<ClientNotesScreen> {
  late final ScreenProtectionManager _screenProtection;

  /// The author chip applied (`null` = «Усі») — a screen-local UI filter.
  String? _authorId;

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
    final String? salonId = widget.salonId;
    final ClientNotesProvider provider = clientNotesProvider(
      client,
      salonId: salonId,
    );
    final AsyncValue<ClientNotesList> async = ref.watch(provider);
    final ClientNotesList? page = async.value;
    final List<ClientNote>? all = page?.items;
    final List<ClientServedMaster> authors = page == null
        ? const <ClientServedMaster>[]
        : _chipAuthors(page);
    final bool showChips = authors.length >= 2;
    // A stale chip (its author gone after a refresh) falls back to «Усі».
    final String? chip = authors.any((a) => a.masterId == _authorId)
        ? _authorId
        : null;
    final List<ClientNote>? notes = all == null || chip == null
        ? all
        : <ClientNote>[
            for (final ClientNote n in all)
              if (_authorKey(n.author) == chip) n,
          ];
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
        onRetry: () => ref.invalidate(provider),
      ),
      data: (ClientNotesList list) => list.items.isEmpty
          ? SalonNoticeCard(
              key: const Key('client-notes-empty'),
              icon: Icons.sticky_note_2_outlined,
              title: l10n.clientNotesEmptyTitle,
              body: l10n.clientNotesEmptyBody,
            )
          : const SizedBox.shrink(),
    );
    final String? pageLabel = switch (page?.viewerRole) {
      ClientNotesViewerRole.owner => l10n.clientNotesPageOwnerSemantics,
      ClientNotesViewerRole.admin => l10n.clientNotesPageAdminSemantics,
      _ => null,
    };
    final String? fallback = widget.backFallbackRoute;
    final Widget scaffold = ProfileScaffold(
      title: l10n.clientNotesTitle,
      backKey: const Key('client-notes-back'),
      onBack: fallback == null ? null : () => context.popOrGo(fallback),
      bodyPadding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.sm,
        VelvetSpacing.lg,
        VelvetSpacing.xxl,
      ),
      // A long history is built lazily: only the visible cards exist.
      slivers: page != null && (hasList || showChips)
          ? <Widget>[
              if (showChips)
                SliverToBoxAdapter(
                  child: MasterChips(
                    masters: authors,
                    selectedId: chip,
                    allLabel: l10n.clientNotesFilterAll,
                    onSelect: (String? id) => setState(() => _authorId = id),
                  ),
                ),
              SliverList.separated(
                key: const Key('client-notes-list'),
                itemCount: notes?.length ?? 0,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(height: VelvetSpacing.sm + 4),
                itemBuilder: (BuildContext context, int i) =>
                    NotePhotoRefreshScope(
                      key: ValueKey<String>(notes![i].id),
                      note: notes[i],
                      onRefresh: () => ref.invalidate(provider),
                      child: ClientNoteCard(
                        note: notes[i],
                        author: page.showsAuthors ? notes[i].author : null,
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
    // D5 — the owner / admin page announces which view it is.
    return PopOrGoScope(
      fallback: fallback,
      child: pageLabel == null
          ? scaffold
          : Semantics(
              key: const Key('client-notes-page-role'),
              container: true,
              label: pageLabel,
              child: scaffold,
            ),
    );
  }

  /// The chip / filter key of an author: the account id, or — once the
  /// account is deleted (`author_user_id` is `ON DELETE SET NULL`, V275) —
  /// `left:<fullName>`. Null = no matchable key (stays under «Усі»).
  static String? _authorKey(ClientNoteAuthor? a) {
    if (a == null) return null;
    final String? id = a.userId;
    if (id != null) return id;
    final String? name = a.fullName;
    return name == null || name.isEmpty ? null : 'left:$name';
  }

  /// D4 — the chip authors: the response's `authors` (a former master
  /// included, an account-less one keyed `left:<name>` and shown as former),
  /// only on the salon-wide page. An author with no name stays under «Усі».
  /// The owner's own chip shows his name, never «Ви».
  static List<ClientServedMaster> _chipAuthors(ClientNotesList page) {
    if (!page.showsAuthors) return const <ClientServedMaster>[];
    return <ClientServedMaster>[
      for (final ClientNoteAuthor a in page.authors)
        if (_authorKey(a) case final String key)
          ClientServedMaster(
            masterId: key,
            name: a.fullName ?? '',
            left: a.left || a.userId == null,
          ),
    ];
  }
}
