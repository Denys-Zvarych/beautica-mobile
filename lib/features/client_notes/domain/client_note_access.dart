// M625 (D1) — which roles reach the client-note feature. Pure domain (the
// router gate imports it too). What a role may DO is the server's verdict
// (`editable` / `writable`, D2), never derived from the role.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';

/// Whether the signed-in user may see the note feature at all (D1): every
/// provider role. What they may DO is the server's verdict (D2).
bool canUseClientNotes(UserRole? role) =>
    role == UserRole.independentMaster ||
    role == UserRole.salonMaster ||
    role == UserRole.salonOwner ||
    role == UserRole.salonAdmin;

/// D3 — the salon-wide viewers: author rows on cards, the master filter.
bool readsSalonWideNotes(UserRole? role) =>
    role == UserRole.salonOwner || role == UserRole.salonAdmin;

/// D3 — the «Майстер» row of the note view / editor: every salon role.
bool showsNoteAuthorRow(UserRole? role) =>
    role == UserRole.salonMaster || readsSalonWideNotes(role);
