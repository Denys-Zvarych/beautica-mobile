// Phase 676 (scope 6) — the three outcomes of `POST /auth/social/{provider}`
// (B672 D1: every outcome is a 200 with `outcome`).
//
// Pure Dart: no Flutter imports. [signupRequired] / [accountExists] carry the
// social ticket — a credential that lives only in `socialFlowProvider` memory
// (AUTH-123) and must never be logged: `toString` is redacted.

import 'package:freezed_annotation/freezed_annotation.dart';

import 'auth_tokens.dart';
import 'register_result.dart';
import 'user.dart';

part 'social_sign_in_result.freezed.dart';

@Freezed(toStringOverride: false)
sealed class SocialSignInResult with _$SocialSignInResult {
  /// The provider identity is linked: a session was issued.
  const factory SocialSignInResult.signedIn({
    required User user,
    required AuthTokens tokens,
  }) = SocialSignedIn;

  /// No account yet: the sign-up wizard continues with [ticket].
  const factory SocialSignInResult.signupRequired({
    required String ticket,
    required String firstName,
    required String lastName,
    required String maskedEmail,
  }) = SocialSignupRequired;

  /// The provider's verified email matches an existing account: link by
  /// password (`/auth/social/link-login`) with [ticket].
  const factory SocialSignInResult.accountExists({
    required String ticket,
    required String maskedEmail,
  }) = SocialAccountExists;

  const SocialSignInResult._();

  @override
  String toString() => switch (this) {
    SocialSignedIn() => 'SocialSignInResult.signedIn()',
    SocialSignupRequired() => 'SocialSignInResult.signupRequired()',
    SocialAccountExists() => 'SocialSignInResult.accountExists()',
  };
}

/// The outcome of the final Google sign-up submit (`AuthNotifier.socialRegister`,
/// ruling S-Q1). The password flow keeps [RegisterResult].
sealed class SocialRegisterOutcome {
  const SocialRegisterOutcome();
}

/// The account was created now, or the in-place re-run signed in the SAME
/// account (same E.164 phone AND role as the draft): the draft's address may
/// be saved.
final class SocialRegisterSameAccount extends SocialRegisterOutcome {
  const SocialRegisterSameAccount(this.result);

  final RegisterResult result;
}

/// The in-place re-run signed in an EXISTING account that is not the draft's
/// (different phone, different role, or no phone): nothing of the draft may be
/// saved onto it.
final class SocialRegisterExistingAccount extends SocialRegisterOutcome {
  const SocialRegisterExistingAccount(this.user);

  final User user;
}
