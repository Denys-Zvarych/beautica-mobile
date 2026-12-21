// Phase 676 — goldens for the Google sign-in surfaces.
//
// Two widths (360 / 414 dp) per surface: the button states, the row (with and
// without divider), the link-mode banner, the error banners, the account
// exists dialog, and the login screen with / without the Google row. Social
// providers are faked; no network.
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/login_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_account_exists_dialog.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_error_banner.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_link_banner.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:flutter/material.dart';

import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/fakes/fake_social_providers.dart';
import 'helpers/golden_pump.dart';

class _IdleAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();
}

const List<double> _widths = <double>[360, 414];

List<Object> _overrides({bool google = true}) => <Object>[
  authProvider.overrideWith(_IdleAuthNotifier.new),
  authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
  secureStorageProvider.overrideWithValue(FakeSecureStorage()),
  socialProvidersProvider.overrideWith(
    FakeSocialProviders.with_(
      google ? const <SocialProvider>{SocialProvider.google} : const {},
    ),
  ),
];

Widget _pad(Widget child) => Scaffold(
  body: SafeArea(
    child: Padding(padding: const EdgeInsets.all(20), child: child),
  ),
);

void _surface(
  String name,
  Widget Function() builder, {
  bool settle = true,
  bool google = true,
}) {
  for (final double width in _widths) {
    goldenTest(
      '$name ${width.toInt()}dp',
      fileName: 'social_${name}_${width.toInt()}',
      constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
      pumpWidget: goldenPumpWidget(
        overrides: _overrides(google: google),
        width: width,
        settle: settle,
      ),
      pumpBeforeTest: settle ? onlyPumpAndSettle : pumpOnce,
      builder: builder,
    );
  }
}

void main() {
  _surface(
    'button_states',
    () => _pad(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SocialSignInButton(provider: SocialProvider.google, onPressed: () {}),
          const SizedBox(height: 12),
          SocialSignInButton(
            provider: SocialProvider.google,
            onPressed: () {},
            loading: true,
          ),
          const SizedBox(height: 12),
          SocialSignInButton(
            provider: SocialProvider.apple,
            onPressed: () {},
            comingSoon: true,
          ),
        ],
      ),
    ),
    settle: false,
  );

  _surface('row_with_divider', () => _pad(SocialSignInRow(onGoogle: () {})));

  _surface(
    'row_no_divider',
    () => _pad(SocialSignInRow(onGoogle: () {}, showDivider: false)),
  );

  _surface(
    'link_banner',
    () =>
        _pad(SocialLinkBanner(maskedEmail: 'o***@gmail.com', onCancel: () {})),
  );

  _surface(
    'error_banners',
    () => _pad(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SocialErrorBanner(failure: const NetworkFailure(), onRetry: () {}),
          const SizedBox(height: 12),
          const SocialErrorBanner(
            failure: SocialAuthFailure(
              code: SocialAuthErrorCode.deviceUnavailable,
            ),
          ),
          const SizedBox(height: 12),
          SocialErrorBanner(
            failure: const SocialAuthFailure(
              code: SocialAuthErrorCode.ticketInvalid,
            ),
            onRetry: () {},
          ),
          const SizedBox(height: 12),
          const SocialErrorBanner(
            failure: SocialAuthFailure(
              code: SocialAuthErrorCode.providerDisabled,
            ),
          ),
        ],
      ),
    ),
  );

  _surface(
    'exists_dialog_email',
    () => const Scaffold(
      body: Center(
        child: SocialAccountExistsDialog(
          match: SocialExistsMatch.email,
          target: 'o***@gmail.com',
        ),
      ),
    ),
  );

  _surface(
    'exists_dialog_phone',
    () => const Scaffold(
      body: Center(
        child: SocialAccountExistsDialog(
          match: SocialExistsMatch.phone,
          target: '+380 •• ••• •• 33',
        ),
      ),
    ),
  );

  _surface('login_with_google', () => const LoginScreen());
  _surface('login_without_google', () => const LoginScreen(), google: false);
}
