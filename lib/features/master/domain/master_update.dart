// Phase 4.3 — MasterUpdate value object.
//
// Carries the editable subset of the master profile fields that the user can
// modify on [MasterEditScreen]. Passed to [MasterRepository.updateMyProfile].
//
// Pure Dart: no Flutter imports. [MasterType] (`../domain/master.dart`) is
// itself pure Dart, so importing it here does not break that rule. Mirrors
// the backend PATCH /independent-masters/me request body (Phase 4.3).

import 'master.dart' show MasterType;

/// Editable profile fields for INDEPENDENT_MASTER and SALON_MASTER — both
/// roles reuse the same edit screens (`personal_info_edit_screen.dart`,
/// `contacts_edit_screen.dart`) and therefore the same update shape.
///
/// Every field is optional: `null` = leave unchanged (the key is omitted from
/// the PATCH), so a form sends only what the user changed (phase 694, D7). The
/// repository trims each value. Per the backend contract an empty [bio] /
/// [instagram] / [professionalTitle] CLEARS the value server-side, whereas a
/// blank [contactPhone] is a no-op (the key is omitted).
final class MasterUpdate {
  const MasterUpdate({
    this.firstName,
    this.lastName,
    this.bio,
    this.contactPhone,
    this.instagram,
    this.professionalTitle,
    this.masterType = MasterType.independentMaster,
  });

  /// Master's given name.
  ///
  /// `null` = leave unchanged (the key is omitted from the PATCH; phase 674 —
  /// the salon owner's «Про вас як майстра» section sends title + bio only).
  final String? firstName;

  /// Master's family name.
  ///
  /// `null` = leave unchanged (key omitted).
  final String? lastName;

  /// Short bio text (max 2000 characters). Empty string means "clear the bio".
  ///
  /// `null` = leave unchanged (key omitted).
  final String? bio;

  /// Contact phone number; it can never be cleared. `null` (or blank) = the
  /// key is omitted from the PATCH. No screen sends it (the phone changes only
  /// through the verification flow).
  final String? contactPhone;

  /// Optional Instagram handle (without `@`). Empty string means "clear it".
  ///
  /// `null` = leave unchanged (key omitted).
  final String? instagram;

  /// Optional professional title (e.g. "Майстер манікюру"). Max 100 chars.
  /// Empty string means "clear it" — same semantics as [bio] and [instagram].
  ///
  /// `null` = leave unchanged (key omitted).
  final String? professionalTitle;

  /// The caller's role, used ONLY by [MasterRepository.updateMyProfile] to
  /// pick the endpoint that admits it — [MasterType.independentMaster] (the
  /// default) PATCHes `/independent-masters/me/profile`,
  /// [MasterType.salonMaster] PATCHes `/masters/me/profile`. Never sent on
  /// the wire itself. Defaults to [MasterType.independentMaster] so every
  /// pre-existing call site (and every test constructing a `const
  /// MasterUpdate(...)` without this field) keeps hitting the same endpoint
  /// it always has — see `master_repository.dart`'s `updateMyProfile` doc for
  /// why [MasterType.salonOwner] is deliberately left on that same default
  /// (no salon-owner-as-master caller exists yet; see the
  /// `project_owner_as_master_multisalon_blocked` decision).
  final MasterType masterType;
}
