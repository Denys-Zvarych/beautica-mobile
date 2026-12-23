// Phase 676 — a [SocialProviders] notifier that never touches the network.
//
// `socialProvidersProvider` fetches `GET /app/config` on first read (the login /
// role / invite screens watch it through `socialButtonsProvider`); a widget
// test that mounts one of those screens without a mocked Dio would hit the real
// client and leave its connect-timeout timer pending. Override with
// `socialProvidersProvider.overrideWith(FakeSocialProviders.new)` for no
// enabled providers (login / register entry still show «або» and a disabled
// Apple «Незабаром», AUTH-113; invite accept shows nothing), or
// `FakeSocialProviders.with_(...)` to enable providers.

import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;

/// Resolves to a fixed set synchronously; [refresh] is a no-op.
class FakeSocialProviders extends SocialProviders {
  FakeSocialProviders([this._enabled = const <SocialProvider>{}]);

  /// A factory for `overrideWith(...)` with [enabled] providers on.
  static FakeSocialProviders Function() with_(Set<SocialProvider> enabled) =>
      () => FakeSocialProviders(enabled);

  final Set<SocialProvider> _enabled;

  @override
  Future<Set<SocialProvider>> build() async => _enabled;

  @override
  Future<void> refresh() async {}
}

/// M688 (D5) — [refresh] counts and switches [providers] off, like a kill
/// switch read back from `/app/config`.
class FlippingSocialProviders extends SocialProviders {
  FlippingSocialProviders(this.providers);

  final Set<SocialProvider> providers;
  int refreshCalls = 0;

  @override
  Future<Set<SocialProvider>> build() async => providers;

  @override
  Future<void> refresh() async {
    refreshCalls++;
    state = const AsyncData<Set<SocialProvider>>(<SocialProvider>{});
  }
}
