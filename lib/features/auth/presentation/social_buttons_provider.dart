// Phase 676 (D4; M678 D4 table) — WHICH social buttons the auth screens draw,
// as a pure function of the server-enabled providers and the platform.
//
//   Android, APPLE absent  → Google (if GOOGLE enabled) + disabled Apple «Незабаром»
//   Android, APPLE present → Google (if GOOGLE enabled) only
//   iOS,     APPLE absent  → disabled Apple «Незабаром» only
//   iOS,     APPLE present  → Apple (enabled) first, then Google (if enabled)
//
// An ENABLED Apple button is drawn only when the app has an Apple handler
// (`appleHandlerAvailable`, false until M678) — otherwise it stays «Незабаром»:
// the server flag alone never makes an unwired button tappable.

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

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
  bool appleHandlerAvailable = false,
}) {
  final bool google = enabled.contains(SocialProvider.google);
  final bool apple = enabled.contains(SocialProvider.apple);
  final bool appleLive = apple && appleHandlerAvailable;
  final bool ios = platform == TargetPlatform.iOS;

  if (ios) {
    return <SocialButtonSpec>[
      if (apple)
        SocialButtonSpec(SocialProvider.apple, comingSoon: !appleLive)
      else
        const SocialButtonSpec(SocialProvider.apple, comingSoon: true),
      if (apple && google) const SocialButtonSpec(SocialProvider.google),
    ];
  }
  return <SocialButtonSpec>[
    if (google) const SocialButtonSpec(SocialProvider.google),
    if (!apple) const SocialButtonSpec(SocialProvider.apple, comingSoon: true),
  ];
}

/// The buttons for this device. While the server flags are loading, or when
/// they failed with no last-known-good copy, the set is empty and so is the
/// result on Android; iOS still shows the disabled Apple button.
@riverpod
List<SocialButtonSpec> socialButtons(Ref ref) {
  final Set<SocialProvider> enabled =
      ref.watch(socialProvidersProvider).value ?? const <SocialProvider>{};
  final List<SocialButtonSpec> specs = resolveSocialButtons(
    enabled: enabled,
    platform: defaultTargetPlatform,
  );
  // Only a disabled Apple chip and nothing live: not worth an «або» row on its
  // own on Android (no Google, nothing to choose between).
  if (defaultTargetPlatform != TargetPlatform.iOS &&
      !specs.any((SocialButtonSpec s) => !s.comingSoon)) {
    return const <SocialButtonSpec>[];
  }
  return specs;
}
