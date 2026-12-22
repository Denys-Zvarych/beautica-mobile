// M623 (D8) — the client-note screens' navigation, one place. Always the
// shared single-flight `pushOnce` (never a raw `Navigator`), named by
// `RouteNames`. The editor's result (`NoteEditorResult`) tells the opener what
// to refresh.

import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/role_home.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:flutter/widgets.dart';

/// M684 (DC11) — the booking-detail route the viewer's role may open: the back
/// fallback of the note screens, which every provider role shares.
String noteBookingDetailRoute(UserRole? role, String bookingId) =>
    switch (role) {
      UserRole.independentMaster => RouteNames.masterBookingDetail(bookingId),
      UserRole.salonMaster => RouteNames.salonMasterBookingDetail(bookingId),
      UserRole.salonOwner ||
      UserRole.salonAdmin => RouteNames.salonStaffBookingDetail(bookingId),
      null => RouteNames.login,
      final UserRole other => roleHomePath(other),
    };

/// What the editor returns to its opener.
enum NoteEditorResult { saved, deleted }

/// «+ Додати нотатку» / «Змінити нотатку» → the editor.
Future<NoteEditorResult?> openNoteEditor(
  BuildContext context,
  String bookingId,
) => context.pushOnce<NoteEditorResult>(
  RouteNames.masterBookingNoteEdit(bookingId),
);

/// [openNoteEditor] + the result snack («Нотатку збережено» / «…видалено»).
/// The opener's providers were already invalidated by the editor's controller.
Future<NoteEditorResult?> openNoteEditorWithFeedback(
  BuildContext context,
  String bookingId,
) async {
  final NoteEditorResult? r = await openNoteEditor(context, bookingId);
  if (r == null || !context.mounted) return r;
  final AppLocalizations l10n = AppLocalizations.of(context);
  showSuccessSnack(
    context,
    r == NoteEditorResult.deleted
        ? l10n.clientNoteDeleted
        : l10n.clientNoteSaved,
  );
  return r;
}

/// A card tap → the note view.
Future<void> openNoteView(BuildContext context, String bookingId) =>
    context.pushOnce<void>(RouteNames.masterBookingNote(bookingId));

/// «Усі нотатки (N) ›» → the list for [client]. [salonId] non-null = an owner
/// / admin's salon-wide page (M625 D1); null = the master's own list.
Future<void> openClientNotes(
  BuildContext context,
  ClientRef client, {
  String? salonId,
}) => context.pushOnce<void>(switch ((client, salonId)) {
  (RegisteredClientRef(:final String userId), null) =>
    RouteNames.masterClientNotesUser(userId),
  (GuestClientRef(:final String bookingId), null) =>
    RouteNames.masterClientNotesGuest(bookingId),
  (RegisteredClientRef(:final String userId), final String s) =>
    RouteNames.salonClientNotesUser(s, userId),
  (GuestClientRef(:final String bookingId), final String s) =>
    RouteNames.salonClientNotesGuest(s, bookingId),
});

/// The note's photos as the shared viewer's model (cache key = photo id, D6).
List<PortfolioPhoto> notePortfolioPhotos(ClientNote note) => <PortfolioPhoto>[
  for (final ClientNotePhoto p in note.photos)
    PortfolioPhoto(id: p.id, url: p.url, cacheKey: p.cacheKey),
];

/// A photo tap → the shared full-screen viewer, spoken «Фото з нотатки n».
Future<void> openNotePhotos(BuildContext context, ClientNote note, int index) =>
    showPortfolioPhotoViewer(
      context,
      notePortfolioPhotos(note),
      index,
      semanticPrefix: AppLocalizations.of(context).clientNotePhotoViewerPrefix,
    );
