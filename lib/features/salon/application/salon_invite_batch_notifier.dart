// Phase 672 (SAL-59) — the salon setup hub's «Команда» page state: up to
// [kMaxInviteRows] draft invite rows, sent one request per row over the
// EXISTING `SalonRepository.inviteStaff` (`POST /salons/{salonId}/invite`; no
// batch endpoint exists — the same method `InviteStaff.submit` calls, no
// parallel HTTP code).
//
// `send()`:
//   1. Client check of every filled row (Ukrainian mobile, no repeat among the
//      rows or against a still-pending invite). Any problem marks its rows and
//      sends NOTHING.
//   2. SEQUENTIALLY (never `Future.wait`: no burst against the per-inviter
//      limit, deterministic order of errors): a success removes the row, a
//      failure keeps it with the server's answer.
//   3. `INVITE_SMS_LIMIT` (429, AUTH-52) stops the loop: that row and every
//      row after it keep the limit failure, nothing further is sent.
//   4. `salonInvitesProvider(salonId)` is invalidated ONCE after the loop.
// A second `send()` while one runs is ignored (double tap). Phones are PII:
// nothing here logs them.

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/shared/validators/identifier_classifier.dart';

import '../data/salon_repository.dart';
import '../domain/invite_draft_row.dart';
import '../domain/salon_invite.dart';
import 'salon_invites_notifier.dart';
import '../../auth/domain/user_role.dart';

part 'salon_invite_batch_notifier.g.dart';

/// Generated provider name: `salonInviteBatchProvider(salonId)`.
@riverpod
class SalonInviteBatch extends _$SalonInviteBatch {
  int _seq = 0;

  String _nextId() => 'row-${_seq++}';

  @override
  SalonInviteBatchState build(String salonId) =>
      SalonInviteBatchState(rows: <InviteDraftRow>[_blank()]);

  InviteDraftRow _blank() => InviteDraftRow(id: _nextId());

  void _setRows(List<InviteDraftRow> rows) =>
      state = state.copyWith(rows: List<InviteDraftRow>.unmodifiable(rows));

  void addRow() {
    if (state.sending || !state.canAddRow) return;
    _setRows(<InviteDraftRow>[...state.rows, _blank()]);
  }

  /// Removes row [id]; the LAST row is cleared instead of removed.
  void removeRow(String id) {
    if (state.sending) return;
    if (state.rows.length == 1) {
      _setRows(<InviteDraftRow>[_blank()]);
      return;
    }
    _setRows(<InviteDraftRow>[
      for (final InviteDraftRow r in state.rows)
        if (r.id != id) r,
    ]);
  }

  /// Typing clears the row's error.
  void setPhone(String id, String phone) => _update(
    id,
    (InviteDraftRow r) =>
        r.copyWith(phone: phone, clientError: null, failure: null),
  );

  void setRole(String id, UserRole role) =>
      _update(id, (InviteDraftRow r) => r.copyWith(role: role));

  void _update(String id, InviteDraftRow Function(InviteDraftRow) change) {
    if (state.sending) return;
    _setRows(<InviteDraftRow>[
      for (final InviteDraftRow r in state.rows) r.id == id ? change(r) : r,
    ]);
  }

  /// Runs the client check; `true` when every filled row passed. Marks the
  /// rows either way.
  bool _validate() {
    final Set<String> seen = <String>{
      for (final SalonInvite i
          in ref.read(salonInvitesProvider(salonId)).value?.pending ??
              const <SalonInvite>[])
        normalizeUaMobile(i.recipientPhone) ?? i.recipientPhone,
    };
    bool ok = true;
    final List<InviteDraftRow> next = <InviteDraftRow>[];
    for (final InviteDraftRow r in state.rows) {
      if (!r.filled) {
        next.add(r.copyWith(clientError: null, failure: null));
        continue;
      }
      final String? phone = normalizeUaMobile(r.phone);
      final InviteRowClientError? error = phone == null
          ? InviteRowClientError.notUaMobile
          : seen.add(phone)
          ? null
          : InviteRowClientError.duplicate;
      ok = ok && error == null;
      next.add(r.copyWith(clientError: error, failure: null));
    }
    _setRows(next);
    return ok;
  }

  /// Sends every filled row; returns how many invitations were sent.
  Future<int> send() async {
    if (state.sending) return 0;
    if (!_validate()) return 0;
    final List<InviteDraftRow> queue = <InviteDraftRow>[
      for (final InviteDraftRow r in state.rows)
        if (r.filled) r,
    ];
    if (queue.isEmpty) return 0;

    state = state.copyWith(sending: true);
    final SalonRepository repository = ref.read(salonRepositoryProvider);
    int sent = 0;
    try {
      for (int i = 0; i < queue.length; i++) {
        final InviteDraftRow row = queue[i];
        // `normalizeUaMobile` passed in `_validate`, so it is non-null here.
        final String phone = normalizeUaMobile(row.phone) ?? row.phone;
        try {
          await repository.inviteStaff(
            salonId: salonId,
            phone: phone,
            role: row.role,
          );
          if (!ref.mounted) return sent;
          sent++;
          _setRows(<InviteDraftRow>[
            for (final InviteDraftRow r in state.rows)
              if (r.id != row.id) r,
          ]);
        } on Failure catch (failure) {
          if (!ref.mounted) return sent;
          final bool limit =
              failure is PhoneIdentityFailure &&
              failure.code == PhoneIdentityErrorCode.inviteSmsLimit;
          // The limit stops the loop: this row AND every one after it keep it.
          final Set<String> marked = limit
              ? <String>{for (final InviteDraftRow r in queue.skip(i)) r.id}
              : <String>{row.id};
          _setRows(<InviteDraftRow>[
            for (final InviteDraftRow r in state.rows)
              marked.contains(r.id) ? r.copyWith(failure: failure) : r,
          ]);
          if (limit) break;
        }
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          sending: false,
          rows: state.rows.isEmpty ? <InviteDraftRow>[_blank()] : state.rows,
        );
      }
    }
    // cycle-safe: `salonInvitesProvider` watches only the salon repository,
    // never this notifier's provider, so no back-edge exists.
    // Nothing sent → the history cannot have changed: no refetch.
    if (sent > 0 && ref.mounted) ref.invalidate(salonInvitesProvider(salonId));
    return sent;
  }
}
