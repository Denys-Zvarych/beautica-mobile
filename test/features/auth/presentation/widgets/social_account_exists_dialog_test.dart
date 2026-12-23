// Phase 676 (D6, D-dev2c; M675 D1.5) — the «Акаунт уже існує» dialog and the
// single dialog-and-route helper `showSocialAccountExistsAndRoute`.
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/state/register_draft_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_account_exists_dialog.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../../helpers/pump_app.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

const Key _open = ValueKey<String>('open-dialog');
const Key _login = ValueKey<String>('social-exists-login');
const Key _forgot = ValueKey<String>('social-exists-forgot');
const Key _cancel = ValueKey<String>('social-exists-cancel');

const SocialAccountExists _exists = SocialAccountExists(
  ticket: 't-link',
  maskedEmail: 'o***@gmail.com',
);

class _Harness {
  _Harness(this.tester, {SocialExistsMatch match = SocialExistsMatch.email})
    : service = FakeSocialSignInService(),
      _match = match;

  final WidgetTester tester;
  final FakeSocialSignInService service;
  final SocialExistsMatch _match;
  SocialExistsChoice? choice;
  late final ProviderContainer container;
  late final GoRouter router;

  Future<void> pump({bool useRouteHelper = false}) async {
    router = GoRouter(
      initialLocation: '/start',
      routes: <RouteBase>[
        GoRoute(
          path: '/start',
          builder: (BuildContext context, _) => Scaffold(
            body: Consumer(
              builder: (BuildContext c, WidgetRef ref, _) => TextButton(
                key: _open,
                onPressed: () async {
                  if (useRouteHelper) {
                    await showSocialAccountExistsAndRoute(
                      c,
                      flow: ref.read(socialFlowProvider.notifier),
                      draft: ref.read(registerDraftProvider.notifier),
                      match: _match,
                      target: 'o***@gmail.com',
                    );
                  } else {
                    choice = await showSocialAccountExistsDialog(
                      c,
                      match: _match,
                      target: 'o***@gmail.com',
                    );
                  }
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.login,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('login-page')),
          ),
        ),
        GoRoute(
          path: RouteNames.forgotPassword,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('forgot-page')),
          ),
        ),
      ],
    );
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        socialSignInServiceProvider.overrideWithValue(service),
      ],
    );
    container = ProviderScope.containerOf(tester.element(find.byKey(_open)));
    container.read(socialFlowProvider.notifier).beginLink(_exists);
    container.read(registerDraftProvider.notifier).start(UserRole.client);
    await tester.tap(find.byKey(_open));
    await tester.pumpAndSettle();
  }
}

void main() {
  group('the dialog', () {
    testWidgets('shows the three actions and the masked email', (tester) async {
      final _Harness h = _Harness(tester);
      await h.pump();

      expect(find.byKey(_login), findsOneWidget);
      expect(find.byKey(_forgot), findsOneWidget);
      expect(find.byKey(_cancel), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (Widget w) =>
              w is Text &&
              w.data == _l10n.socialExistsBodyEmail('o***@gmail.com', 'Google'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the phone variant names the phone', (tester) async {
      final _Harness h = _Harness(tester, match: SocialExistsMatch.phone);
      await h.pump();

      expect(
        find.byWidgetPredicate(
          (Widget w) =>
              w is Text &&
              w.data == _l10n.socialExistsBodyPhone('o***@gmail.com', 'Google'),
        ),
        findsOneWidget,
      );
    });

    for (final (Key key, SocialExistsChoice expected)
        in <(Key, SocialExistsChoice)>[
          (_login, SocialExistsChoice.signInWithPassword),
          (_forgot, SocialExistsChoice.forgotPassword),
          (_cancel, SocialExistsChoice.cancel),
        ]) {
      testWidgets('tapping $key returns ${expected.name}', (tester) async {
        final _Harness h = _Harness(tester);
        await h.pump();

        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();

        expect(h.choice, expected);
        expect(
          find.byKey(const ValueKey<String>('social-exists-dialog')),
          findsNothing,
        );
      });
    }

    testWidgets('a barrier dismissal counts as cancel', (tester) async {
      final _Harness h = _Harness(tester);
      await h.pump();

      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      expect(h.choice, SocialExistsChoice.cancel);
    });

    testWidgets('semantics: three buttons, the two links >= 48 dp tall', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final _Harness h = _Harness(tester);
      await h.pump();

      // Every action is exposed as a labelled button to assistive tech.
      for (final String label in <String>[
        _l10n.socialExistsLogin,
        _l10n.socialExistsCancel,
        _l10n.loginForgotPassword,
      ]) {
        final SemanticsNode n = tester.getSemantics(
          find.bySemanticsLabel(RegExp(RegExp.escape(label))).first,
        );
        expect(
          n.getSemanticsData().flagsCollection.isButton,
          isTrue,
          reason: label,
        );
      }
      expect(
        tester.getSize(find.byKey(_forgot)).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(_cancel)).height,
        greaterThanOrEqualTo(48),
      );
      handle.dispose();
    });
  });

  group('showSocialAccountExistsAndRoute (D-dev2c)', () {
    testWidgets('cancel discards the ticket, signs out ONCE, goes to login', (
      tester,
    ) async {
      final _Harness h = _Harness(tester);
      await h.pump(useRouteHelper: true);

      await tester.tap(find.byKey(_cancel));
      await tester.pumpAndSettle();

      expect(h.container.read(socialFlowProvider).isIdle, isTrue);
      expect(h.container.read(socialFlowProvider).ticket, isNull);
      expect(h.service.signOutCalls, 1);
      expect(find.byKey(const ValueKey<String>('login-page')), findsOneWidget);
      expect(h.container.read(registerDraftProvider), isNull);
    });

    testWidgets('F2: cancel with a hung signOut reaches login and wipes the '
        'draft at once', (tester) async {
      final _Harness h = _Harness(tester);
      await h.pump(useRouteHelper: true);
      h.service.signOutHangs = true;

      await tester.tap(find.byKey(_cancel));
      await tester.pump();

      expect(h.container.read(registerDraftProvider), isNull);
      // fixed-wait-ok: the route transition only, well under the 3 s limit.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey<String>('login-page')), findsOneWidget);
      // fixed-wait-ok: drains the D13 sign-out limit.
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('«Увійти паролем» keeps the link-mode ticket, no signOut, '
        'goes to login', (tester) async {
      final _Harness h = _Harness(tester);
      await h.pump(useRouteHelper: true);

      await tester.tap(find.byKey(_login));
      await tester.pumpAndSettle();

      expect(h.container.read(socialFlowProvider).isLink, isTrue);
      expect(h.container.read(socialFlowProvider).ticket, 't-link');
      expect(h.service.signOutCalls, 0);
      expect(find.byKey(const ValueKey<String>('login-page')), findsOneWidget);
      expect(h.container.read(registerDraftProvider), isNull);
    });

    testWidgets('«Забули пароль?» keeps the ticket, goes to login with '
        'forgot-password pushed on top', (tester) async {
      final _Harness h = _Harness(tester);
      await h.pump(useRouteHelper: true);

      await tester.tap(find.byKey(_forgot));
      await tester.pumpAndSettle();

      expect(h.container.read(socialFlowProvider).isLink, isTrue);
      expect(h.service.signOutCalls, 0);
      expect(find.byKey(const ValueKey<String>('forgot-page')), findsOneWidget);
      expect(h.container.read(registerDraftProvider), isNull);
      h.router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('login-page')), findsOneWidget);
    });
  });
  group('provider-aware copy (L1)', () {
    testWidgets('Apple: the body names Apple and no Google text appears', (
      tester,
    ) async {
      await tester.pumpApp(
        const SocialAccountExistsDialog(
          match: SocialExistsMatch.email,
          target: 'x***@privaterelay.appleid.com',
          provider: SocialProvider.apple,
        ),
      );

      expect(
        find.text(
          _l10n.socialExistsBodyEmail('x***@privaterelay.appleid.com', 'Apple'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Google'), findsNothing);
    });
  });
}
