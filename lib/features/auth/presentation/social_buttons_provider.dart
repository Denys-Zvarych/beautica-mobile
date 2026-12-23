// Phase 676 (D4; M678 D4 table) — WHICH social buttons the auth screens draw,
// as a pure function of the server-enabled providers and the platform.
//
//   Android, APPLE absent  → Google (if GOOGLE enabled) + disabled Apple «Незабаром»
//   Android, APPLE present → Google (if GOOGLE enabled) only
//   iOS,     APPLE absent  → disabled Apple «Незабаром» only
//   iOS,     APPLE present  → Apple (enabled) first, then Google (if enabled)
//
// M678: Apple is wired (`AppleSocialSignInService`), so the server flag alone
// makes the iPhone Apple button live. Google never shows on iPhone without Apple
// enabled (AUTH-113, App Store 4.8): a disabled Apple button is not a working
// equivalent login.

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/config/google_sign_in_config.dart';
import '../domain/social_provider.dart';
import 'social_providers_provider.dart';

part 'social_buttons_provider.g.dart';

/// One button of the row.
@immutable
final class SocialButtonSpec {
  const SocialButtonSpec(this.provider, {this.comingSoon = false});

  final SocialProvider provider;

  /// Drawn sunk with the «Незабаром» chip; never tappable.
  final bool comingSoon;

  @override
  bool operator ==(Object other) =>
      other is SocialButtonSpec &&
      other.provider == provider &&
      other.comingSoon == comingSoon;

  @override
  int get hashCode => Object.hash(provider, comingSoon);
}

/// The buttons to draw, in order. Empty = draw nothing (no divider either).
List<SocialButtonSpec> resolveSocialButtons({
  required Set<SocialProvider> enabled,
  required TargetPlatform platform,
  bool googleIosConfigured = true,
}) {
  final bool google = enabled.contains(SocialProvider.google);
  final bool apple = enabled.contains(SocialProvider.apple);
  final bool ios = platform == TargetPlatform.iOS;

  if (ios) {
    return <SocialButtonSpec>[
      SocialButtonSpec(SocialProvider.apple, comingSoon: !apple),
      // M688 (M-A1): without the iOS OAuth client id the Google button could
      // only report "unavailable".
      if (apple && google && googleIosConfigured)
        const SocialButtonSpec(SocialProvider.google),
    ];
  }
  return <SocialButtonSpec>[
    if (google) const SocialButtonSpec(SocialProvider.google),
    if (!apple) const SocialButtonSpec(SocialProvider.apple, comingSoon: true),
  ];
}

/// Whether this build carries the iOS Google OAuth client id (M688, M-A1).
/// A provider only so tests can supply the compile-time define.
@riverpod
bool googleIosConfigured(Ref ref) => googleIosClientId != null;

/// The buttons for this device. While the server flags are loading, or when
/// they failed with no last-known-good copy, the set is empty: the result is
/// the disabled Apple button alone, on both platforms (AUTH-113).
@riverpod
List<SocialButtonSpec> socialButtons(Ref ref) {
  final Set<SocialProvider> enabled =
      ref.watch(socialProvidersProvider).value ?? const <SocialProvider>{};
  return resolveSocialButtons(
    enabled: enabled,
    platform: defaultTargetPlatform,
    googleIosConfigured: ref.watch(googleIosConfiguredProvider),
  );
}
