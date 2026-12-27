// M688 (M-Q7, M-E4, M-E11) — E2E: a returning-user Google sign-in that fails:
// no connection, a refused token, an inactive account (bare 401) and a
// provider switched off meanwhile. Each shows the banner, stays on /login and
// never creates or ends a session.
//
// M698 (AUTH-172): the sheet itself refuses or is dismissed. The REAL service
// and plugin adapter run over a fake platform.
//
// NO PATROL FLOW: the provider sheet is faked (the account sheet is an OS
// surface).
import 'package:beautica_mobile/features/auth/data/google_sign_in_adapter.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../test/helpers/fakes/fake_google_sign_in_platform.dart';
import '../test/helpers/fakes/fake_secure_storage.dart';
import '../test/helpers/fakes/fake_social_sign_in_service.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

const Key _google = ValueKey<String>('login-google');
const Key _banner = ValueKey<String>('social_error_banner');

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  for (final (String name, ({int? status, String? code}) failure, String? copy)
      in <(String, ({int? status, String? code}), String?)>[
        ('no connection', (status: null, code: null), null),
        (
          '401 SOCIAL_TOKEN_INVALID',
          (status: 401, code: 'SOCIAL_TOKEN_INVALID'),
          _l10n.socialErrFailed(_l10n.socialProviderGoogle),
        ),
        (
          'an inactive account (bare 401)',
          (status: 401, code: null),
          _l10n.socialErrFailed(_l10n.socialProviderGoogle),
        ),
        (
          '403 SOCIAL_PROVIDER_DISABLED',
          (status: 403, code: 'SOCIAL_PROVIDER_DISABLED'),
          _l10n.socialErrProviderDisabled(_l10n.socialProviderGoogle),
        ),
      ]) {
    testWidgets('Google sign-in, $name → banner on /login, no session', (
      tester,
    ) async {
      final bool disabled = failure.status == 403;
      List<String> providers = const <String>['GOOGLE'];
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..socialGoogleFailure = failure
        ..wireAppConfig(minVersionCode: 0, socialProviders: () => providers);
      final FakeSecureStorage storage = FakeSecureStorage();
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        storage: storage,
        mountUpdateGate: true,
        extraOverrides: <Object>[
          socialSignInServiceProvider.overrideWithValue(
            FakeSocialSignInService(),
          ),
        ],
      );
      final int configCalls = fb.appConfigCalls;
      if (disabled) providers = const <String>[];

      await AppHarness.tapVisible(tester, find.byKey(_google));
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.login);
      expect(find.byKey(_banner), findsOneWidget);
      if (copy != null) expect(find.text(copy), findsOneWidget);
      expect(await storage.readRefreshToken(), isNull);
      expect(fb.logoutCalls, 0);
      expect(fb.socialGoogleCalls, 1, reason: 'no automatic retry');
      if (disabled) {
        expect(fb.appConfigCalls, configCalls + 1);
        expect(find.byKey(_google), findsNothing);
      } else {
        expect(find.byKey(_google), findsOneWidget);
      }
    });
  }

  group('the Google sheet fails (M698)', () {
    late GoogleSignInPlatform original;
    late FakeGoogleSignInPlatform platform;

    setUp(() {
      original = GoogleSignInPlatform.instance;
      platform = FakeGoogleSignInPlatform();
      GoogleSignInPlatform.instance = platform;
      PluginGoogleSignInAdapter.resetForTesting();
      GoogleSocialSignInService.debugResetReports();
    });
    tearDown(() {
      PluginGoogleSignInAdapter.resetForTesting();
      GoogleSocialSignInService.debugResetReports();
      GoogleSignInPlatform.instance = original;
    });

    GoogleSocialSignInService sheet() => GoogleSocialSignInService(
      adapter: const PluginGoogleSignInAdapter(),
      serverClientId: 'test-web-client',
      report: (String _, Map<String, String> _) async {},
    );

    GoogleSignInException canceled(String description) => GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: description,
    );

    testWidgets('refused after the account pick → banner, then a retry signs '
        'in', (tester) async {
      platform.authenticateError = canceled('[16] Account reauth failed.');
      final FakeBackend fb = FakeBackend()..currentRole = UserRole.client;
      final FakeSecureStorage storage = FakeSecureStorage();
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet(),
        storage: storage,
      );

      await AppHarness.tapLoginGoogle(tester);
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.login);
      expect(find.byKey(_banner), findsOneWidget);
      expect(
        find.text(_l10n.socialErrFailed(_l10n.socialProviderGoogle)),
        findsOneWidget,
      );
      expect(await storage.readRefreshToken(), isNull);
      expect(platform.authenticateCalls, 1);
      expect(fb.socialGoogleCalls, 0);

      fb.socialGoogleOutcomes.replaceRange(0, 1, <String>['SIGNED_IN']);
      platform.authenticateError = null;
      await AppHarness.tapLoginGoogle(tester);
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(find.byKey(_banner), findsNothing);
      expect(fb.socialGoogleCalls, 1);
    });

    testWidgets('dismissed by the user → nothing shows', (tester) async {
      platform.authenticateError = canceled(
        'activity is cancelled by the user.',
      );
      final FakeBackend fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.bootWithGoogle(
        tester,
        fb,
        sheet(),
      );

      await AppHarness.tapLoginGoogle(tester);
      await AppHarness.settle(tester);

      AppHarness.expectLocation(router, RouteNames.login);
      expect(find.byKey(_banner), findsNothing);
      expect(
        tester
            .widget<SocialSignInButton>(
              find.ancestor(
                of: find.byKey(_google),
                matching: find.byType(SocialSignInButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(platform.authenticateCalls, 1);
      expect(fb.socialGoogleCalls, 0);
    });
  });
}
