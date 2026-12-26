// Phase 677 (D2, AUTH-105) — one sign-in provider linked to the account, as
// `GET /users/me/identities` lists it. Pure Dart.

import 'package:freezed_annotation/freezed_annotation.dart';

import 'social_provider.dart';

part 'linked_identity.freezed.dart';

/// M690 (D1, B689) — what a link did to the notifications email. [adopted]:
/// the server made the provider email the notifications email; [unchanged] for
/// anything else (absent, unknown, the identities list).
enum EmailOutcome { adopted, unchanged }

/// A linked provider identity. [maskedEmail] is already masked by the backend
/// (`o***@gmail.com`) — display only; `null` when the provider sent none.
@freezed
abstract class LinkedIdentity with _$LinkedIdentity {
  const factory LinkedIdentity({
    required SocialProvider provider,
    String? maskedEmail,
    DateTime? linkedAt,
    @Default(EmailOutcome.unchanged) EmailOutcome emailOutcome,
  }) = _LinkedIdentity;
}
