// M623 — the read providers of the client-note feature.
//
// D4 / M625 D1 — role gate: the block and the list call the repository ONLY
// for the provider roles (INDEPENDENT_MASTER, SALON_MASTER, SALON_OWNER,
// SALON_ADMIN). Any other role (client, signed-out) gets an empty answer with
// NO request. Read-only for owner / admin comes from the server's `editable` /
// `writable` flags, never from the role (D2). The role is
// watched through the identity-only `authUserRoleOrNull` selector, never a
// bare `authProvider` (a silent token refresh must not rebuild/destroy state).

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_access.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:beautica_mobile/features/client_notes/domain/client_note_access.dart';

part 'client_note_providers.g.dart';

/// The block on «Деталі запису» and the note view's source (`.note`).
@riverpod
Future<ClientNoteBlock> clientNoteBlock(Ref ref, String bookingId) {
  final UserRole? role = ref.watch(authProvider.select(authUserRoleOrNull));
  if (!canUseClientNotes(role)) {
    return Future<ClientNoteBlock>.value(ClientNoteBlock.none);
  }
  final CancelToken token = CancelToken();
  ref.onDispose(token.cancel);
  return ref
      .watch(clientNoteRepositoryProvider)
      .getBlock(bookingId, cancelToken: token);
}

/// Every note the viewer may read about [client], newest first. [salonId]
/// non-null = the owner / admin salon-wide page (D1).
@riverpod
Future<ClientNotesList> clientNotes(
  Ref ref,
  ClientRef client, {
  String? salonId,
}) {
  final UserRole? role = ref.watch(authProvider.select(authUserRoleOrNull));
  if (!canUseClientNotes(role)) {
    return Future<ClientNotesList>.value(const ClientNotesList());
  }
  final CancelToken token = CancelToken();
  ref.onDispose(token.cancel);
  return ref
      .watch(clientNoteRepositoryProvider)
      .listForClient(client, salonId: salonId, cancelToken: token);
}
