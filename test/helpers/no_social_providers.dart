// Phase 676 — test double that pins the server-enabled social providers to
// "none" without a network call. No live provider: the auth screens show the
// disabled Apple button only (AUTH-113).
//
// The login / role-selection / invite screens watch `socialButtonsProvider`,
// which reads `socialProvidersProvider` -> `GET /app/config`. A widget test that
// mounts one of those screens through the REAL Dio would leave its connect-
// timeout timer pending. `pumpApp` / `pumpRoutedApp` / `makeTestContainer`
// PREPEND [kNoSocialProvidersOverride] by default (same opt-out shape as
// `withDefaultNoUnread`): a test that wants Google on passes its own
// `socialProvidersProvider` override, which suppresses the default.

import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';

import 'fakes/fake_social_providers.dart';

/// Pins `socialProvidersProvider` to the empty set (no live button, no fetch).
final Object kNoSocialProvidersOverride = socialProvidersProvider.overrideWith(
  FakeSocialProviders.new,
);

/// Prepends [kNoSocialProvidersOverride] to [overrides] UNLESS the caller
/// already overrides `socialProvidersProvider`.
List<Object> withDefaultNoSocialProviders(List<Object> overrides) {
  final bool callerOverrides = overrides.any(
    (Object o) => o is Override && o.origin == socialProvidersProvider,
  );
  return callerOverrides
      ? overrides
      : <Object>[kNoSocialProvidersOverride, ...overrides];
}
