// Phase 672 — one editable row of the salon setup hub's «Команда» page: a
// phone typed by the owner plus the role to invite it as, and what the last
// send attempt said about it. Pure Dart.

import 'package:freezed_annotation/freezed_annotation.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';

part 'invite_draft_row.freezed.dart';

/// Per-send cap = the hourly invite-SMS cap per inviter (AUTH-52).
const int kMaxInviteRows = 10;

/// A problem found on the device before anything is sent.
enum InviteRowClientError {
  /// Not a Ukrainian mobile number (M515 classifier).
  notUaMobile,

  /// The number repeats another row or is already invited.
  duplicate,
}

@freezed
abstract class InviteDraftRow with _$InviteDraftRow {
  const InviteDraftRow._();

  const factory InviteDraftRow({
    /// Stable identity of the row (never the list index: rows are removed).
    required String id,
    @Default('') String phone,
    @Default(UserRole.salonMaster) UserRole role,

    /// Set by the pre-send check; blocks the whole send.
    InviteRowClientError? clientError,

    /// What the server answered for this row's request; the row stays.
    Failure? failure,
  }) = _InviteDraftRow;

  /// Anything typed counts as filled; the format check judges it.
  static final RegExp _nonDigit = RegExp(r'\D');

  bool get filled => phone.replaceAll(_nonDigit, '').isNotEmpty;

  bool get hasError => clientError != null || failure != null;
}

/// The page's draft rows plus the in-flight flag.
@freezed
abstract class SalonInviteBatchState with _$SalonInviteBatchState {
  const SalonInviteBatchState._();

  const factory SalonInviteBatchState({
    required List<InviteDraftRow> rows,
    @Default(false) bool sending,
  }) = _SalonInviteBatchState;

  int get filledCount => rows.where((InviteDraftRow r) => r.filled).length;

  bool get canAddRow => rows.length < kMaxInviteRows;
}
