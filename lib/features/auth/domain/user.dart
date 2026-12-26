// Phase 2.3 — User domain model.
//
// Immutable value object representing a Beautica user as returned by the
// backend. Uses `freezed` for value equality, copyWith, and pattern matching;
// `json_serializable` for JSON round-tripping.
//
// The [_UserRoleConverter] translates between Dart's lowercase enum values and
// the backend's SCREAMING_SNAKE_CASE strings so that the rest of the domain
// layer only ever works with [UserRole] — never raw strings.
//
// Pure Dart: no Flutter imports anywhere in this file.

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../location/domain/settlement.dart';
import 'user_role.dart';

part 'user.freezed.dart';
part 'user.g.dart';

/// M690 (D1, B689) — which provider manages the notifications email. [none] =
/// the user does (also: absent / unknown on the wire).
enum EmailManagedBy { none, google, apple }

/// [JsonConverter] that bridges [UserRole] ↔ the backend wire string.
///
/// Applied via `@_UserRoleConverter()` on the [User.role] field so that
/// `json_serializable` delegates the conversion automatically.
class _UserRoleConverter implements JsonConverter<UserRole, String> {
  const _UserRoleConverter();

  @override
  UserRole fromJson(String json) => UserRole.fromWire(json);

  @override
  String toJson(UserRole role) => role.toWire;
}

/// An authenticated Beautica user.
///
/// Cached in `flutter_secure_storage` as JSON (key: [StorageKeys.userJson])
/// to allow offline bootstrap without a round-trip on cold start.
@freezed
abstract class User with _$User {
  const User._();

  const factory User({
    /// Backend-assigned UUID for the user.
    required String id,

    /// The user's email address, or `null` for a phone-registered account
    /// (M515, AUTH-D11 — email is optional for every role; login accepts a
    /// phone or an email, AUTH-08).
    String? email,

    /// The role that governs which features this user can access.
    @_UserRoleConverter() required UserRole role,

    /// Optional first name; may be null for newly-registered accounts.
    String? firstName,

    /// Optional last name; may be null for newly-registered accounts.
    String? lastName,

    /// Optional phone number (E.164-ish); null until the user supplies it.
    String? phoneNumber,

    /// Backend UUID of the user's city; null when no location is set.
    String? cityId,

    /// Backend UUID of the user's district; null when no location is set.
    String? districtId,

    /// Backend UUID of the oblast that contains the user's city; null when no
    /// city is set. Populated by GET /users/me — lets the locality cascade seed
    /// its oblast selection directly instead of scanning every oblast's cities.
    String? oblastId,

    /// Resolved display name of the user's city (e.g. "Київ"); null when no
    /// city is set. Populated by GET /users/me — absent on the login response.
    String? cityName,

    /// Resolved display name of the user's oblast/region; null when unset.
    /// Populated by GET /users/me — absent on the login response.
    String? oblastName,

    /// Raw wire `citySettlementType` of the saved settlement (`CITY` / `TOWN` /
    /// `VILLAGE` / `SETTLEMENT`); null when no city is set or the response
    /// predates phase-330. Only ever feeds [savedSettlement]'s label prefix.
    String? citySettlementType,

    /// Bare hromada adjective of the saved settlement — populated by the server
    /// ONLY when the name is ambiguous in its oblast; never derived here.
    String? cityHromadaName,

    /// Resolved display name of the user's district; null when unset.
    /// Populated by GET /users/me — absent on the login response.
    String? districtName,

    /// Free-text street name; null when no location is set.
    String? street,

    /// Building number; null when no location is set.
    String? buildingNo,

    /// Optional location note (e.g. entrance / floor hints); null when unset.
    String? locationNote,

    /// Backend UUID of the salon this user is staff of; null for roles that
    /// are not salon staff (CLIENT, INDEPENDENT_MASTER) and for SALON_OWNER
    /// (an owner can own MANY salons — see `UserProfileResponse.salonId`
    /// backend doc — so a single session-wide id cannot represent ownership;
    /// the authoritative list for an owner is `GET /salons/mine`, Phase
    /// 21.1). Populated by GET /users/me for SALON_ADMIN — the mechanism by
    /// which an admin is routed to their own salon (`salonManageGuard`,
    /// `app_router.dart`).
    String? salonId,

    /// Free-text "about me" copy. Populated by GET /users/me; absent on the
    /// login response. Null/empty means the user never wrote one.
    String? bio,

    /// Verbatim stored Instagram contact (bare handle, "@"-prefixed, or a full
    /// URL — the backend stores exactly what the user typed). Populated by
    /// GET /users/me; absent on the login response.
    String? instagram,

    /// Self-declared professional title (e.g. «Барбер»), shown in place of the
    /// generic role label. Populated by GET /users/me.
    String? professionalTitle,

    /// Backend Phase 265 — whether an ACTIVE `masterType = SALON_OWNER` master
    /// row exists for this user, i.e. whether a `SALON_OWNER` also performs
    /// services themselves. It is the render gate for the master section of
    /// `OwnerOwnProfileScreen`.
    ///
    /// Deliberately NULLABLE, and `null` does NOT mean `false`: it means the
    /// response predates the field (an older backend, or a `User` rehydrated
    /// from a secure-storage blob cached before this field existed). Since the
    /// backend auto-creates the row on first-salon registration, the default
    /// for an existing owner is ON — so treating an absent field as `false`
    /// would hide the master section from an owner who has one. Only an
    /// explicit `false` is a proven negative; `null` is resolved by probing
    /// `GET /masters/me` (see `owner_own_profile_notifier.dart`).
    bool? hasMasterProfile,

    /// Phase 367 — the user's OWN avatar URL (https), for every role. Populated
    /// by GET /users/me (backend 344); absent on the login response. `null`
    /// means no photo — every avatar surface then shows the monogram. Written
    /// only by the self-avatar upload flow (`POST`/`DELETE /media/avatar`),
    /// which patches it in place via `AuthNotifier.patchAvatarUrl`.
    String? avatarUrl,

    /// M517 (AUTH-45) — `true` once the phone was confirmed by an SMS code.
    /// Populated by GET /users/me only; `null` = unknown (login response, an
    /// older cached blob), never read as "unverified".
    bool? phoneVerified,

    /// M517 (AUTH-45, AUTH-D12) — ISO date by which the phone must be
    /// confirmed: today for any account without a verified phone, `null` once
    /// verified (or when unknown). Its presence alone triggers the blocking
    /// add-phone step ([mustAddPhone]) — there is no deadline to compare.
    String? phoneRequiredBy,

    /// M517 (AUTH-50, AUTH-D17) — `true` once a notifications email is
    /// confirmed. Populated by GET /users/me only; `null` = unknown, which
    /// hides every email prompt (only an explicit `false` shows one).
    bool? emailVerified,

    /// M677 (D2, AUTH-105) — `true` when the account has a password. `false`
    /// for a social-only account (it can create one). Populated by GET
    /// /users/me; DEFAULTS to `true` when absent (an older backend, an old
    /// cached blob, the login response) so «Створити пароль» is never offered
    /// wrongly.
    @Default(true) bool hasPassword,

    /// M690 (D1) — the provider that manages the notifications email (the
    /// address is then read-only). Populated by GET /users/me only.
    // freezed forwards it to the generated field, the lint's false positive.
    // ignore: invalid_annotation_target
    @JsonKey(unknownEnumValue: EmailManagedBy.none)
    @Default(EmailManagedBy.none)
    EmailManagedBy emailManagedBy,
  }) = _User;

  /// M517 (AUTH-D12) — the account has no verified phone and must add one
  /// before reaching any other app surface. Only an explicit server signal
  /// (`phoneRequiredBy` present, phone not verified) counts: an unknown
  /// (`null`) profile never blocks.
  bool get mustAddPhone => phoneRequiredBy != null && phoneVerified != true;

  /// M517 (AUTH-D17 a) — the confirmed notifications email, or `null` when
  /// none is confirmed (the profile row then reads «Додати»).
  String? get confirmedEmail {
    final String? e = email;
    return emailVerified == true && e != null && e.isNotEmpty ? e : null;
  }

  /// M517 (AUTH-D17 b/c) — an email prompt may show: the server said
  /// explicitly that no email is confirmed.
  bool get lacksConfirmedEmail => emailVerified == false;

  factory User.fromJson(Map<String, dynamic> json) => _$UserFromJson(json);

  /// The saved locality as a [Settlement], for [composeSavedSettlementLabel];
  /// `null` when no city name is set.
  Settlement? get savedSettlement => Settlement.fromSaved(
    id: cityId,
    name: cityName,
    settlementType: citySettlementType,
    hromadaName: cityHromadaName,
    oblastName: oblastName,
  );
}
