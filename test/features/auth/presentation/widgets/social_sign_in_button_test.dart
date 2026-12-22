// Phase 676 (D15, M675 D2) — SocialSignInButton / SocialSignInRow /
// resolveSocialButtons: states, 48 dp, semantics, the G mark outside semantics.
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_error_banner.dart';
import 'package:beautica_mobile/features/auth/presentation/social_buttons_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'dart:ui' show Tristate;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/fakes/fake_social_providers.dart';
import '../../../../helpers/pump_app.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();
const Key _btn = ValueKey<String>('social_google');

Future<void> _pumpButton(
  WidgetTester tester, {
  VoidCallback? onPressed,
  bool loading = false,
  bool comingSoon = false,
  SocialProvider provider = SocialProvider.google,
}) => tester.pumpApp(
  Center(
    child: SizedBox(
      width: 180,
      child: SocialSignInButton(
        provider: provider,
        onPressed: onPressed,
        loading: loading,
        comingSoon: comingSoon,
      ),
    ),
  ),
);

void main() {
  group('SocialSignInButton', () {
    testWidgets('enabled: tap fires the callback once; height >= 48 dp', (
      tester,
    ) async {
      var taps = 0;
      await _pumpButton(tester, onPressed: () => taps++);

      await tester.tap(find.byKey(_btn));
      await tester.pump();

      expect(taps, 1);
      expect(tester.getSize(find.byKey(_btn)).height, greaterThanOrEqualTo(48));
      expect(VelvetSizes.cta, greaterThanOrEqualTo(48));
    });

    testWidgets(
      'enabled: semantics is «Продовжити з Google», an enabled button',
      (tester) async {
        final SemanticsHandle h = tester.ensureSemantics();
        await _pumpButton(tester, onPressed: () {});

        final SemanticsNode n = tester.getSemantics(find.byKey(_btn));

        expect(n.label, _l10n.socialContinueWithGoogle);
        expect(n.getSemanticsData().flagsCollection.isButton, isTrue);
        expect(n.getSemanticsData().flagsCollection.isEnabled, Tristate.isTrue);
        h.dispose();
      },
    );

    testWidgets('the multicolour G mark is excluded from semantics', (
      tester,
    ) async {
      final SemanticsHandle h = tester.ensureSemantics();
      await _pumpButton(tester, onPressed: () {});

      expect(find.byType(GoogleGMark), findsOneWidget);
      final SemanticsNode n = tester.getSemantics(find.byKey(_btn));
      // One spoken label only; neither the visible «Google» text nor the mark
      // adds a second label.
      expect(n.label, _l10n.socialContinueWithGoogle);
      expect(
        find.descendant(
          of: find.byType(GoogleGMark),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      h.dispose();
    });

    testWidgets('loading: taps are absorbed and the spoken label says busy', (
      tester,
    ) async {
      final SemanticsHandle h = tester.ensureSemantics();
      var taps = 0;
      await _pumpButton(tester, onPressed: () => taps++, loading: true);

      await tester.tap(find.byKey(_btn), warnIfMissed: false);
      await tester.pump();

      expect(taps, 0);
      expect(find.byType(GoogleGMark), findsNothing);
      expect(
        tester.getSemantics(find.byKey(_btn)).label,
        _l10n.socialButtonBusySemantics(_l10n.socialContinueWithGoogle),
      );
      h.dispose();
    });

    testWidgets('no callback (role not chosen / another call in flight): '
        'not tappable', (tester) async {
      await _pumpButton(tester);

      await tester.tap(find.byKey(_btn), warnIfMissed: false);
      await tester.pump();

      // Nothing to assert on a null callback except that it never throws and
      // the mark is still the live one.
      expect(find.byType(GoogleGMark), findsOneWidget);
    });

    testWidgets('disabled with hint (coming soon): not tappable, no callback, '
        'semantics enabled:false + «незабаром»', (tester) async {
      final SemanticsHandle h = tester.ensureSemantics();
      var taps = 0;
      await _pumpButton(
        tester,
        provider: SocialProvider.apple,
        onPressed: () => taps++,
        comingSoon: true,
      );
      const Key soon = ValueKey<String>('social_apple_soon');

      await tester.tap(find.byKey(soon), warnIfMissed: false);
      await tester.pump();

      expect(taps, 0);
      final SemanticsNode n = tester.getSemantics(find.byKey(soon));
      expect(n.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(n.getSemanticsData().flagsCollection.isEnabled, Tristate.isFalse);
      expect(
        n.label.toLowerCase(),
        contains(_l10n.socialComingSoon.toLowerCase()),
      );
      expect(find.byType(ComingSoonChip), findsOneWidget);
      expect(tester.getSize(find.byKey(soon)).height, greaterThanOrEqualTo(48));
      h.dispose();
    });
  });

  group('resolveSocialButtons (M678 D4 table, Apple off)', () {
    const Set<SocialProvider> g = <SocialProvider>{SocialProvider.google};

    test('Android, GOOGLE on: Google + disabled Apple', () {
      expect(
        resolveSocialButtons(enabled: g, platform: TargetPlatform.android),
        const <SocialButtonSpec>[
          SocialButtonSpec(SocialProvider.google),
          SocialButtonSpec(SocialProvider.apple, comingSoon: true),
        ],
      );
    });

    test('Android, nothing on: only the disabled Apple spec', () {
      expect(
        resolveSocialButtons(
          enabled: const <SocialProvider>{},
          platform: TargetPlatform.android,
        ),
        const <SocialButtonSpec>[
          SocialButtonSpec(SocialProvider.apple, comingSoon: true),
        ],
      );
    });

    test('M678: an enabled APPLE flag makes the iPhone Apple button live', () {
      final List<SocialButtonSpec> s = resolveSocialButtons(
        enabled: const <SocialProvider>{SocialProvider.apple},
        platform: TargetPlatform.iOS,
      );

      expect(s.single, const SocialButtonSpec(SocialProvider.apple));
    });
  });

  group('SocialSignInRow', () {
    Future<void> pumpRow(
      WidgetTester tester, {
      required Set<SocialProvider> enabled,
      VoidCallback? onGoogle,
      bool loading = false,
      bool rowEnabled = true,
      double width = 360,
    }) async {
      await tester.pumpApp(
        Padding(
          padding: const EdgeInsets.all(16),
          child: SocialSignInRow(
            onGoogle: onGoogle ?? () {},
            googleLoading: loading,
            enabled: rowEnabled,
            googleKey: const ValueKey<String>('row-google'),
          ),
        ),
        width: width,
        overrides: <Object>[
          socialProvidersProvider.overrideWith(
            FakeSocialProviders.with_(enabled),
          ),
        ],
      );
      // The loading spinner never settles.
      await tester.pump();
      await tester.pump();
    }

    testWidgets('GOOGLE on (Android): Google + disabled Apple side by side, '
        'half width each, divider shown', (tester) async {
      await pumpRow(
        tester,
        enabled: const <SocialProvider>{SocialProvider.google},
      );

      final Rect google = tester.getRect(
        find.byKey(const ValueKey<String>('row-google')),
      );
      final Rect apple = tester.getRect(
        find.byKey(const ValueKey<String>('social_apple_soon')),
      );
      expect(google.width, closeTo(apple.width, 1));
      expect(google.top, closeTo(apple.top, 1));
      expect(find.byType(OrDivider), findsOneWidget);
    });

    testWidgets('no provider (Android): the disabled Apple alone, full width, '
        'divider shown (AUTH-113)', (tester) async {
      await pumpRow(tester, enabled: const <SocialProvider>{});

      final Finder apple = find.byKey(
        const ValueKey<String>('social_apple_soon'),
      );
      expect(apple, findsOneWidget);
      expect(
        tester.getSize(apple).width,
        closeTo(tester.getSize(find.byType(SocialSignInRow)).width, 1),
      );
      expect(find.byType(SocialSignInButton), findsOneWidget);
      expect(find.byType(OrDivider), findsOneWidget);
    });

    testWidgets('APPLE without GOOGLE (Android): the whole row (divider '
        'included) is absent', (tester) async {
      await pumpRow(
        tester,
        enabled: const <SocialProvider>{SocialProvider.apple},
      );

      expect(find.byKey(const ValueKey<String>('row-google')), findsNothing);
      expect(find.byType(OrDivider), findsNothing);
      expect(find.byType(SocialSignInButton), findsNothing);
    });

    testWidgets('a tap runs onGoogle; loading / disabled absorb it', (
      tester,
    ) async {
      var taps = 0;
      await pumpRow(
        tester,
        enabled: const <SocialProvider>{SocialProvider.google},
        onGoogle: () => taps++,
      );
      await tester.tap(find.byKey(const ValueKey<String>('row-google')));
      await tester.pump();
      expect(taps, 1);

      await pumpRow(
        tester,
        enabled: const <SocialProvider>{SocialProvider.google},
        onGoogle: () => taps++,
        loading: true,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('row-google')),
        warnIfMissed: false,
      );
      await pumpRow(
        tester,
        enabled: const <SocialProvider>{SocialProvider.google},
        onGoogle: () => taps++,
        rowEnabled: false,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('row-google')),
        warnIfMissed: false,
      );
      await tester.pump();

      expect(taps, 1);
    });
  });

  group('SocialErrorBanner (phase 676, INFO-a)', () {
    testWidgets('announces itself to screen readers (isLiveRegion)', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      var retries = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
          home: Scaffold(
            body: SocialErrorBanner(
              failure: const NetworkFailure(),
              onRetry: () => retries++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Finder banner = find.byKey(
        const ValueKey<String>('social_error_banner'),
      );
      expect(banner, findsOneWidget);
      final Finder liveRegion = find.descendant(
        of: banner,
        matching: find.byWidgetPredicate(
          (Widget w) => w is Semantics && w.properties.liveRegion == true,
        ),
      );
      expect(liveRegion, findsOneWidget);
      handle.dispose();
    });
  });
}
