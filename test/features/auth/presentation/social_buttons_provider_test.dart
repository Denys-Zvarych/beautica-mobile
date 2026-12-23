// Phase 678 (D4) — socialButtonsProvider: the full matrix
// {android, ios} x {not loaded, [], [GOOGLE], [APPLE], [GOOGLE, APPLE]}.
// Each cell asserts WHICH buttons are present, in order, and whether each is
// enabled or disabled («Незабаром»).
import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_buttons_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_social_providers.dart';

class _NotLoaded extends SocialProviders {
  @override
  Future<Set<SocialProvider>> build() =>
      Completer<Set<SocialProvider>>().future;

  @override
  Future<void> refresh() async {}
}

const SocialButtonSpec _google = SocialButtonSpec(SocialProvider.google);
const SocialButtonSpec _apple = SocialButtonSpec(SocialProvider.apple);
const SocialButtonSpec _appleSoon = SocialButtonSpec(
  SocialProvider.apple,
  comingSoon: true,
);

Future<List<SocialButtonSpec>> _resolve(
  TargetPlatform platform,
  SocialProviders Function() providers, {
  bool iosClientId = true,
}) async {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final ProviderContainer c = ProviderContainer(
    overrides: [
      socialProvidersProvider.overrideWith(providers),
      googleIosConfiguredProvider.overrideWithValue(iosClientId),
    ],
  );
  addTearDown(c.dispose);
  c.listen(socialProvidersProvider, (_, _) {});
  await Future<void>.delayed(Duration.zero);
  return c.read(socialButtonsProvider);
}

SocialProviders Function() _with(Set<SocialProvider> s) =>
    FakeSocialProviders.with_(s);

void main() {
  group('Android', () {
    test('not loaded: only the disabled Apple (AUTH-113)', () async {
      expect(
        await _resolve(TargetPlatform.android, _NotLoaded.new),
        const <SocialButtonSpec>[_appleSoon],
      );
    });

    test('[]: only the disabled Apple (AUTH-113)', () async {
      expect(
        await _resolve(TargetPlatform.android, _with(const <SocialProvider>{})),
        const <SocialButtonSpec>[_appleSoon],
      );
    });

    test('[GOOGLE]: Google enabled + Apple disabled «Незабаром»', () async {
      expect(
        await _resolve(
          TargetPlatform.android,
          _with(const <SocialProvider>{SocialProvider.google}),
        ),
        const <SocialButtonSpec>[_google, _appleSoon],
      );
    });

    test('[APPLE]: no Google, Apple hidden (AUTH-D33): nothing', () async {
      expect(
        await _resolve(
          TargetPlatform.android,
          _with(const <SocialProvider>{SocialProvider.apple}),
        ),
        isEmpty,
      );
    });

    test('[GOOGLE, APPLE]: Google only, no Apple widget', () async {
      final List<SocialButtonSpec> r = await _resolve(
        TargetPlatform.android,
        _with(const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        }),
      );

      expect(r, const <SocialButtonSpec>[_google]);
      expect(
        r.any((SocialButtonSpec s) => s.provider == SocialProvider.apple),
        isFalse,
      );
    });
  });

  group('iOS', () {
    test('no iOS client id → no Google button (M688 M-A1)', () async {
      final List<SocialButtonSpec> buttons = await _resolve(
        TargetPlatform.iOS,
        _with(const <SocialProvider>{
          SocialProvider.google,
          SocialProvider.apple,
        }),
        iosClientId: false,
      );

      expect(buttons, const <SocialButtonSpec>[
        SocialButtonSpec(SocialProvider.apple),
      ]);
    });

    test('not loaded: only the disabled Apple', () async {
      expect(
        await _resolve(TargetPlatform.iOS, _NotLoaded.new),
        const <SocialButtonSpec>[_appleSoon],
      );
    });

    test('[]: only the disabled Apple', () async {
      expect(
        await _resolve(TargetPlatform.iOS, _with(const <SocialProvider>{})),
        const <SocialButtonSpec>[_appleSoon],
      );
    });

    test(
      '[GOOGLE]: only the disabled Apple, Google hidden (AUTH-113)',
      () async {
        expect(
          await _resolve(
            TargetPlatform.iOS,
            _with(const <SocialProvider>{SocialProvider.google}),
          ),
          const <SocialButtonSpec>[_appleSoon],
        );
      },
    );

    test('[APPLE]: Apple enabled alone', () async {
      expect(
        await _resolve(
          TargetPlatform.iOS,
          _with(const <SocialProvider>{SocialProvider.apple}),
        ),
        const <SocialButtonSpec>[_apple],
      );
    });

    test('[GOOGLE, APPLE]: Apple first, then Google, both enabled', () async {
      expect(
        await _resolve(
          TargetPlatform.iOS,
          _with(const <SocialProvider>{
            SocialProvider.google,
            SocialProvider.apple,
          }),
        ),
        const <SocialButtonSpec>[_apple, _google],
      );
    });
  });
}
