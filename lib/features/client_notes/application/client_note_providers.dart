// M623 — the read providers of the client-note feature.
//
// D4 — role gate: the block and the list call the repository ONLY for the
// INDEPENDENT_MASTER. Any other role (salon roles, client, signed-out) gets an
// empty answer with NO request (stage 2, phase 625, widens this). The role is
// watched through the identity-only `authUserRoleOrNull` selector, never a
// bare `authProvider` (a silent token refresh must not rebuild/destroy state).

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'client_note_providers.g.dart';

/// Whether the signed-in user may see the note feature at all (D4).
bool canUseClientNotes(UserRole? role) => role == UserRole.independentMaster;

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

/// Every note the viewer may read about [client], newest first.
@riverpod
Future<List<ClientNote>> clientNotes(Ref ref, ClientRef client) {
  final UserRole? role = ref.watch(authProvider.select(authUserRoleOrNull));
  if (!canUseClientNotes(role)) {
    return Future<List<ClientNote>>.value(const <ClientNote>[]);
  }
  final CancelToken token = CancelToken();
  ref.onDispose(token.cancel);
  return ref
      .watch(clientNoteRepositoryProvider)
      .listForClient(client, cancelToken: token);
}
