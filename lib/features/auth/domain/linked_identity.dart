// Phase 677 (D2, AUTH-105) — one sign-in provider linked to the account, as
// `GET /users/me/identities` lists it. Pure Dart.

import 'package:freezed_annotation/freezed_annotation.dart';

import 'social_provider.dart';

part 'linked_identity.freezed.dart';

/// A linked provider identity. [maskedEmail] is already masked by the backend
/// (`o***@gmail.com`) — display only; `null` when the provider sent none.
@freezed
abstract class LinkedIdentity with _$LinkedIdentity {
  const factory LinkedIdentity({
    required SocialProvider provider,
    String? maskedEmail,
    DateTime? linkedAt,
  }) = _LinkedIdentity;
}
