// Phase 677 (D4, AUTH-108) — the step-up proof a sign-in-method change (link,
// unlink) or a contact change (phone / email) carries: the CURRENT PASSWORD
// when the account has one, otherwise a FRESH Google ID token (`reauthToken`).
// A password account never gets Google step-up (B672 D8).
//
// Pure Dart. Both variants are credentials: `toString` is redacted.

import 'social_provider.dart';

/// The proof of a step-up.
sealed class StepUp {
  const StepUp();
}

/// The account's current password.
final class PasswordStepUp extends StepUp {
  const PasswordStepUp(this.password);

  final String password;

  @override
  String toString() => 'PasswordStepUp(<redacted>)';
}

/// A fresh provider ID token for the provider already linked to the account.
final class ReauthStepUp extends StepUp {
  const ReauthStepUp({required this.provider, required this.token});

  final SocialProvider provider;
  final String token;

  @override
  String toString() => 'ReauthStepUp(${provider.name}, <redacted>)';
}
